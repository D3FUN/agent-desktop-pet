const UTF8 = new TextDecoder('utf-8', {fatal: true});
const MAX_LINE_BYTES = 4 * 1024 * 1024;
export const RECENT_MS = 10 * 60 * 1000;

export function logRoots(getenv, home) {
    const claudeConfig = (getenv('CLAUDE_CONFIG_DIR') ?? '').split(',').map(path => path.trim());
    const codexHome = getenv('CODEX_HOME')?.trim() || '~/.codex';
    // GNOME Shell and an interactive terminal can have different working directories.
    const absolute = path => {
        if (path === '~')
            return home;
        if (path.startsWith('~/'))
            return home + path.slice(1);
        return path.startsWith('/') ? path : null;
    };

    const claude = [...claudeConfig, '~/.claude', '~/.config/claude']
        .map(absolute).filter(path => path !== null)
        .map(path => path.replace(/\/+$/, '') + '/projects');
    const codex = absolute(codexHome);
    return {claude: [...new Set(claude)], codex: codex ? [codex.replace(/\/+$/, '') + '/sessions'] : []};
}

export class JSONLines {
    _parts = [];
    _length = 0;

    push(bytes, accept) {
        let start = 0;
        while (start < bytes.length) {
            const newline = bytes.indexOf(10, start);
            const end = newline === -1 ? bytes.length : newline;
            this._length += end - start;
            if (this._length <= MAX_LINE_BYTES) {
                if (end > start)
                    this._parts.push(bytes.subarray(start, end));
                if (newline !== -1 && this._length > 0)
                    this._emit(accept);
            } else {
                this._parts = [];
            }

            if (newline === -1)
                break;
            this._parts = [];
            this._length = 0;
            start = newline + 1;
        }
    }

    _emit(accept) {
        // Decode whole lines, since a multibyte UTF-8 character can span reads.
        let bytes = this._parts[0];
        if (this._parts.length > 1) {
            bytes = new Uint8Array(this._length);
            let start = 0;
            for (const part of this._parts) {
                bytes.set(part, start);
                start += part.length;
            }
        }

        let record;
        try {
            record = JSON.parse(UTF8.decode(bytes));
        } catch {
            return;
        }
        accept(record);
    }
}

function tokenCount(value) {
    if (typeof value === 'string' && /^\d+$/.test(value))
        value = Number(value);
    return Number.isSafeInteger(value) && value >= 0 ? value : 0;
}

function rateWindow(window, at) {
    if (!Number.isFinite(window?.used_percent) || window.used_percent < 0)
        return null;
    let resetsAt = null;
    if (Number.isFinite(window.resets_at))
        resetsAt = window.resets_at * 1000;
    else if (Number.isFinite(window.resets_in_seconds))
        resetsAt = at + window.resets_in_seconds * 1000;
    return {used: window.used_percent, minutes: tokenCount(window.window_minutes), resetsAt};
}

export function startOfDay(now) {
    const date = new Date(now);
    return date.setHours(0, 0, 0, 0);
}

export class SessionLog {
    activity = null;
    quota = null;
    usage = new Map();
    unkeyed = null;
    _usageDay = null;

    constructor(agent, subagent = false) {
        this.agent = agent;
        this.subagent = subagent;
    }

    add(record, now) {
        const at = typeof record?.timestamp === 'string' ? Date.parse(record.timestamp) : NaN;
        if (!Number.isFinite(at))
            return;

        if (this.agent === 'claude') {
            const message = record.message;
            if (!message || typeof message !== 'object' || Array.isArray(message) ||
                message.model === '<synthetic>')
                return;
            if (record.type === 'assistant' || record.type === 'user') {
                if (!this.subagent) {
                    const ready = record.type === 'assistant' && message.stop_reason === 'end_turn';
                    this._setActivity(ready ? 'ready' : 'working', at);
                }
                if (record.type === 'assistant' && message.usage)
                    this._addUsage(record, message, at, now);
            }
        } else if (record.type === 'event_msg') {
            const payload = record.payload;
            switch (payload?.type) {
            case 'task_started':
            case 'turn_started':
                this._setActivity('working', at);
                break;
            case 'task_complete':
            case 'turn_complete':
                this._setActivity('ready', at);
                break;
            case 'token_count': {
                const primary = rateWindow(payload.rate_limits?.primary, at);
                const secondary = rateWindow(payload.rate_limits?.secondary, at);
                if ((primary || secondary) && at >= (this.quota?.at ?? -Infinity))
                    this.quota = {at, primary, secondary};
                break;
            }
            }
        }
    }

    _setActivity(status, at) {
        if (at >= (this.activity?.at ?? -Infinity))
            this.activity = {status, at};
    }

    pruneUsage(now) {
        const day = startOfDay(now);
        if (this._usageDay !== day) {
            this._usageDay = day;
            this.usage.clear();
            this.unkeyed = null;
        }
    }

    _addUsage(record, message, at, now) {
        this.pruneUsage(now);
        if (at < this._usageDay || at > now)
            return;
        const usage = message.usage;
        const tokens = tokenCount(usage.input_tokens) + tokenCount(usage.output_tokens) +
            tokenCount(usage.cache_creation_input_tokens);
        const cacheRead = tokenCount(usage.cache_read_input_tokens);
        if (tokens === 0 && cacheRead === 0)
            return;

        if (typeof message.id === 'string') {
            const requestId = typeof record.requestId === 'string' ? record.requestId : '';
            const key = JSON.stringify([message.id, requestId]);
            if (!this.usage.has(key))
                this.usage.set(key, {tokens, cacheRead});
        } else {
            this.unkeyed ??= {tokens: 0, cacheRead: 0};
            this.unkeyed.tokens += tokens;
            this.unkeyed.cacheRead += cacheRead;
        }
    }
}

export function summarizeLogs(logs, now) {
    const snapshot = {claude: {state: 'none'}, codex: {state: 'none'}, usage: null, quota: null};
    const seen = new Set();
    const addUsage = sample => {
        snapshot.usage ??= {tokens: 0, cacheRead: 0};
        snapshot.usage.tokens += sample.tokens;
        snapshot.usage.cacheRead += sample.cacheRead;
    };

    for (const log of logs) {
        const agent = snapshot[log.agent];
        const activity = log.activity;
        if (activity && activity.at <= now && now - activity.at <= RECENT_MS) {
            if (activity.status === 'working') {
                agent.state = 'working';
            } else {
                agent.completedAt = Math.max(agent.completedAt ?? -Infinity, activity.at);
                if (agent.state === 'none')
                    agent.state = 'ready';
            }
        }

        if (log.agent === 'claude') {
            log.pruneUsage(now);
            if (log.unkeyed)
                addUsage(log.unkeyed);
            for (const [key, sample] of log.usage) {
                if (!seen.has(key)) {
                    seen.add(key);
                    addUsage(sample);
                }
            }
        } else if (log.quota && log.quota.at > (snapshot.quota?.at ?? -Infinity)) {
            snapshot.quota = log.quota;
        }
    }
    return snapshot;
}
