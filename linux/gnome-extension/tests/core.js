import {JSONLines, logRoots, RECENT_MS, SessionLog, summarizeLogs} from '../log-parser.js';
import {PetPhysics} from '../physics.js';
import {check, equal, test} from './assert.js';

const now = new Date(2026, 10, 28, 12).getTime();
const stamp = (offset = 0) => new Date(now + offset).toISOString();
const encode = new TextEncoder();

await test('physics walks, changes frames, blinks, and turns at both edges', () => {
    const pet = new PetPhysics();
    pet.setRange(12);
    equal(pet.frame, 'blink');
    pet.step(0.1);
    equal(pet.x, 6);
    pet.step(0.1);
    equal([pet.x, pet.facingRight, pet.frame], [12, false, 'walk2']);
    pet.step(0.1);
    equal(pet.frame, 'walk1');
    pet.step(0.1);
    equal([pet.x, pet.facingRight], [0, true]);
    pet.step(0.1);
    pet.setRange(2);
    equal(pet.x, 2);
    pet.setRange(-10);
    pet.step(0.1);
    equal([pet.x, pet.frame], [0, 'idle']);
});

await test('jump has ascent, descent, landing, and a pause that preserves position', () => {
    const pet = new PetPhysics();
    pet.setRange(300);
    pet.step(0.5);
    equal(pet.x, 6);
    equal(pet.jump(), true);
    equal(pet.jump(), false);
    pet.step(0.1);
    equal(pet.frame, 'jump');
    const height = pet.height;
    check(height > 0, 'pet should leave the floor');
    pet.paused = true;
    pet.step(0.1);
    equal([pet.x, pet.height, pet.jump()], [6, height, false]);
    pet.paused = false;
    pet.step(0.1);
    pet.step(0.1);
    equal(pet.frame, 'fall');
    check(pet.height > height, 'pet should reach its apex before falling');
    for (let i = 0; i < 3; i++)
        pet.step(0.1);
    equal([pet.x, pet.height, pet.frame], [6, 0, 'land']);
    pet.step(0.1);
    pet.step(0.1);
    pet.step(0.1);
    equal(pet.x, 12);
});

await test('JSONL assembles byte chunks, ignores malformed lines, and waits for newline', () => {
    const lines = new JSONLines();
    const rows = [];
    const accept = value => rows.push(value);
    const utf8 = encode.encode('{"text":"питомец"}\r\n{invalid}\n');
    const split = utf8.indexOf(0xd0) + 1;
    lines.push(utf8.subarray(0, split), accept);
    equal(rows, []);
    lines.push(utf8.subarray(split), accept);
    lines.push(Uint8Array.of(0xff, 10), accept);
    lines.push(encode.encode('{"done":true}'), accept);
    equal(rows, [{text: 'питомец'}]);
    lines.push(encode.encode('\n\n'), accept);
    equal(rows, [{text: 'питомец'}, {done: true}]);
});

await test('JSONL discards an oversized line and keeps following records', () => {
    const lines = new JSONLines();
    const rows = [];
    lines.push(new Uint8Array(4 * 1024 * 1024 + 1), value => rows.push(value));
    lines.push(encode.encode('\n{"kept":true}\n'), value => rows.push(value));
    equal(rows, [{kept: true}]);
});

await test('log roots reuse CLI overrides and expand home without shell commands', () => {
    const env = {CLAUDE_CONFIG_DIR: ' ~/custom/, /absolute, ~/.claude, relative', CODEX_HOME: '~/codex-alt/'};
    equal(logRoots(key => env[key], '/home/test'), {
        claude: ['/home/test/custom/projects', '/absolute/projects',
            '/home/test/.claude/projects', '/home/test/.config/claude/projects'],
        codex: ['/home/test/codex-alt/sessions'],
    });
    equal(logRoots(() => null, '/home/test').codex, ['/home/test/.codex/sessions']);
    equal(logRoots(key => key === 'CODEX_HOME' ? 'relative' : null, '/home/test').codex, []);
});

await test('Claude tracks turns and sums today’s usage with cross-file deduplication', () => {
    const main = new SessionLog('claude');
    const subagent = new SessionLog('claude', true);
    const reply = {
        type: 'assistant', timestamp: stamp(-3), requestId: 'request-1',
        message: {
            id: 'message-1', stop_reason: 'tool_use',
            usage: {input_tokens: 17, output_tokens: '3', cache_creation_input_tokens: 2,
                cache_read_input_tokens: 50},
        },
    };
    main.add({type: 'user', timestamp: stamp(-4), message: {}}, now);
    equal(main.activity.status, 'working');
    main.add(reply, now);
    main.add(reply, now);
    main.add({...reply, timestamp: stamp(), message: 'invalid message'}, now);
    subagent.add(reply, now);
    subagent.add({...reply, requestId: 'request-2'}, now);
    main.add({...reply, timestamp: stamp(-86_400_000), requestId: 'older'}, now);
    main.add({...reply, message: {...reply.message, model: '<synthetic>'}}, now);
    main.add({...reply, timestamp: stamp(-1), message: {...reply.message, stop_reason: 'end_turn'}}, now);
    const summary = summarizeLogs([main, subagent], now);
    equal(summary.claude, {state: 'ready', completedAt: now - 1});
    equal(summary.usage, {tokens: 44, cacheRead: 100});
    equal(subagent.activity, null);
    equal(summarizeLogs([main, subagent], now + 86_400_000).usage, null);
});

await test('Codex keeps the newest valid recorded quota when activity is stale or missing', () => {
    const first = new SessionLog('codex');
    const second = new SessionLog('codex');
    const add = (log, type, offset, extra = {}) => log.add({
        type: 'event_msg', timestamp: stamp(offset), payload: {type, ...extra},
    }, now);
    add(first, 'task_started', -4);
    add(second, 'turn_started', -3);
    add(first, 'task_complete', -2);
    equal(summarizeLogs([first, second], now).codex.state, 'working');
    add(second, 'turn_complete', -1);
    equal(summarizeLogs([first, second], now).codex, {state: 'ready', completedAt: now - 1});
    add(first, 'token_count', -100, {rate_limits: {primary: {used_percent: 1}}});
    add(second, 'token_count', -20, {rate_limits: {
        primary: {used_percent: 17.5, window_minutes: 300, resets_at: 1_800_000_000},
        secondary: {used_percent: 38, window_minutes: 10080, resets_in_seconds: 60},
    }});
    add(second, 'token_count', -10);
    add(second, 'token_count', -5, {rate_limits: {primary: {used_percent: '99'}}});
    const summary = summarizeLogs([second, first], now + RECENT_MS + 1);
    equal(summary.codex.state, 'none');
    equal(summary.claude.state, 'none');
    equal(summary.quota, {at: now - 20,
        primary: {used: 17.5, minutes: 300, resetsAt: 1_800_000_000_000},
        secondary: {used: 38, minutes: 10080, resetsAt: now - 20 + 60_000}});
});
