import Gio from 'gi://Gio';
import GLib from 'gi://GLib';

import {AgentLogWatcher} from '../log-watcher.js';
import {equal, test} from './assert.js';

const encode = new TextEncoder();

function append(file, text) {
    const stream = file.append_to(Gio.FileCreateFlags.NONE, null);
    try {
        stream.write_all(encode.encode(text), null);
    } finally {
        stream.close(null);
    }
}

function event(type, at, fields = {}) {
    return JSON.stringify({
        type: 'event_msg', timestamp: new Date(at).toISOString(), payload: {type, ...fields},
    });
}

async function withFixture(run) {
    const path = GLib.dir_make_tmp('claude-pet-test-XXXXXX');
    const directory = Gio.File.new_for_path(path);
    const root = directory.get_child('sessions');
    const projects = directory.get_child('projects');
    const claude = projects.get_child('synthetic.jsonl');
    const log = root.get_child('synthetic.jsonl');
    const replacement = root.get_child('replacement.tmp');
    const symlink = root.get_child('symlink.jsonl');
    const outside = directory.get_child('outside.jsonl');
    const watcher = new AgentLogWatcher({claude: [projects.get_path()], codex: [root.get_path()]});
    try {
        await run({root, projects, claude, log, replacement, symlink, outside, watcher});
    } finally {
        watcher.stop();
        for (const file of [symlink, replacement, log, outside, claude, projects, root, directory]) {
            if (file.query_exists(null))
                file.delete(null);
        }
    }
}

await test('Gio tolerates missing roots', () => withFixture(async ({watcher}) => {
    const snapshot = await watcher.poll();
    equal([snapshot.claude.state, snapshot.codex.state, snapshot.quota], ['none', 'none', null]);
}));

await test('Gio refuses concurrent polls and cancels in-flight reads', () => withFixture(async ({watcher}) => {
    const pending = watcher.poll();
    const overlapping = watcher.poll();
    watcher.stop();
    equal(await overlapping, null);
    equal(await pending, null);
    equal(await watcher.poll(), null);
}));

await test('Gio appends incrementally, handles malformed records, replaces files, and skips symlinks', () =>
    withFixture(async ({root, log, replacement, symlink, outside, watcher}) => {
        const now = Date.now() - 1000;
        root.make_directory(null);
        append(outside, event('token_count', now, {rate_limits: {primary: {used_percent: 99}}}) + '\n');
        symlink.make_symbolic_link(outside.get_path(), null);
        append(log, event('task_started', now - 10) + '\n{broken}\n');
        equal((await watcher.poll()).codex.state, 'working');
        equal((await watcher.poll()).quota, null);

        const complete = event('task_complete', now - 2);
        append(log, complete.slice(0, -1));
        equal((await watcher.poll()).codex.state, 'working');
        append(log, complete.slice(-1) + '\n' +
            event('token_count', now - 1, {rate_limits: {primary: {used_percent: 37}}}) + '\n');
        const completed = await watcher.poll();
        equal([completed.codex.state, completed.quota.primary.used], ['ready', 37]);

        const fresh = event('turn_started', now) + '\n';
        append(replacement, fresh + '{}\n'.repeat(200));
        replacement.move(log, Gio.FileCopyFlags.OVERWRITE, null, null);
        const rotated = await watcher.poll();
        equal([rotated.codex.state, rotated.quota], ['working', null]);

        // Reuse the inode and grow past the previous offset before the watcher polls.
        const stream = log.open_readwrite(null);
        try {
            stream.truncate(0, null);
            stream.get_output_stream().write_all(encode.encode(
                event('turn_complete', now + 1) + '\n' + '{"ignored":true}\n'.repeat(200)), null);
        } finally {
            stream.close(null);
        }
        equal((await watcher.poll()).codex.state, 'ready');

        log.delete(null);
        equal((await watcher.poll()).codex.state, 'none');
    }));

await test('Gio bounds the first read and does not count already consumed Claude rows twice', () =>
    withFixture(async ({projects, claude, watcher}) => {
        projects.make_directory(null);
        const record = JSON.stringify({
            type: 'assistant', timestamp: new Date().toISOString(),
            message: {stop_reason: 'end_turn', usage: {input_tokens: 17}},
        });
        append(claude, '{}\n'.repeat(90_000) + record + '\n');
        equal((await watcher.poll()).usage, null);
        equal((await watcher.poll()).usage, {tokens: 17, cacheRead: 0});
        equal((await watcher.poll()).usage, {tokens: 17, cacheRead: 0});
        append(claude, record + '\n');
        equal((await watcher.poll()).usage, {tokens: 34, cacheRead: 0});
    }));
