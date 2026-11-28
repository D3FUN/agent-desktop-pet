import Gio from 'gi://Gio';
import GLib from 'gi://GLib';

import {JSONLines, logRoots, RECENT_MS, SessionLog, startOfDay, summarizeLogs} from './log-parser.js';

const SCAN_INTERVAL_MS = 10_000;
const CHUNK_BYTES = 32 * 1024;
const FILE_BUDGET = 256 * 1024;
const POLL_BUDGET = 2 * 1024 * 1024;
const ANCHOR_BYTES = 128;
const NOFOLLOW = Gio.FileQueryInfoFlags.NOFOLLOW_SYMLINKS;
const ATTRIBUTES = 'standard::name,standard::type,standard::size,standard::is-symlink,id::file,time::modified,time::modified-usec';

function gio(object, method, ...args) {
    return new Promise((resolve, reject) => {
        object[method + '_async'](...args, (_source, result) => {
            try {
                resolve(object[method + '_finish'](result));
            } catch (error) {
                reject(error);
            }
        });
    });
}

function version(info) {
    return {
        id: info.get_attribute_string('id::file'),
        size: info.get_size(),
        modified: info.get_attribute_uint64('time::modified') * 1000 +
            info.get_attribute_uint32('time::modified-usec') / 1000,
    };
}

function sameVersion(a, b) {
    return a !== null && a.id === b.id && a.size === b.size && a.modified === b.modified;
}

function isSymlink(info) {
    return info.get_attribute_boolean('standard::is-symlink');
}

function regular(info) {
    return info.get_file_type() === Gio.FileType.REGULAR && !isSymlink(info);
}

function fileError(error) {
    return error instanceof GLib.Error && error.domain === Gio.io_error_quark();
}

class WatchedLog {
    constructor(file, agent, subagent, listed) {
        this.file = file;
        this.agent = agent;
        this.subagent = subagent;
        this.listed = listed;
        this._reset();
    }

    _reset() {
        this.offset = 0;
        this.stamp = null;
        this.summary = new SessionLog(this.agent, this.subagent);
        this._lines = new JSONLines();
        this._anchor = new Uint8Array();
    }

    needsRead(now) {
        return this.offset !== this.listed.size || !sameVersion(this.stamp, this.listed) ||
            now - this.listed.modified <= RECENT_MS;
    }

    async read(budget, cancellable) {
        const priority = GLib.PRIORITY_LOW;
        const info = await gio(this.file, 'query_info', ATTRIBUTES, NOFOLLOW, priority, cancellable);
        if (!regular(info)) {
            this._reset();
            return 0;
        }
        const beforeOpen = version(info);
        this.listed = beforeOpen;
        if (this.offset === beforeOpen.size && sameVersion(this.stamp, beforeOpen))
            return 0;

        const stream = await gio(this.file, 'read', priority, cancellable);
        try {
            const opened = await gio(stream, 'query_info', ATTRIBUTES, priority, cancellable);
            const stamp = version(opened);
            if (!regular(opened) || !stamp.id || stamp.id !== beforeOpen.id) {
                this._reset();
                return 0;
            }

            const rewritten = this.stamp && (stamp.id !== this.stamp.id ||
                stamp.size < this.stamp.size ||
                (stamp.size === this.stamp.size && stamp.modified !== this.stamp.modified));
            if (rewritten || !(await this._matchesAnchor(stream, priority, cancellable)))
                this._reset();

            this.stamp = stamp;
            this.listed = stamp;
            stream.seek(this.offset, GLib.SeekType.SET, cancellable);
            const end = Math.min(stamp.size, this.offset + budget);
            const start = this.offset;
            while (this.offset < end) {
                const count = Math.min(CHUNK_BYTES, end - this.offset);
                const block = (await gio(stream, 'read_bytes', count, priority, cancellable)).get_data();
                if (!block?.length)
                    break;
                const now = Date.now();
                this._lines.push(block, record => this.summary.add(record, now));
                this._remember(block);
                this.offset += block.length;
            }
            return this.offset - start;
        } finally {
            await gio(stream, 'close', priority, null);
        }
    }

    async _matchesAnchor(stream, priority, cancellable) {
        if (this._anchor.length === 0)
            return true;
        // Detect copy-truncate followed by enough appends to overtake the old offset.
        stream.seek(this.offset - this._anchor.length, GLib.SeekType.SET, cancellable);
        const block = (await gio(stream, 'read_bytes', this._anchor.length, priority, cancellable)).get_data();
        return block?.length === this._anchor.length && block.every((byte, i) => byte === this._anchor[i]);
    }

    _remember(block) {
        const tail = block.subarray(Math.max(0, block.length - ANCHOR_BYTES));
        const previous = this._anchor.subarray(Math.max(0, this._anchor.length + tail.length - ANCHOR_BYTES));
        this._anchor = new Uint8Array(previous.length + tail.length);
        this._anchor.set(previous);
        this._anchor.set(tail, previous.length);
    }
}

export class AgentLogWatcher {
    _files = new Map();
    _cancellable = new Gio.Cancellable();
    _nextScan = 0;
    _polling = false;

    constructor(roots = logRoots(GLib.getenv, GLib.get_home_dir())) {
        this._roots = roots;
    }

    stop() {
        this._cancellable.cancel();
        this._files.clear();
    }

    async poll() {
        if (this._polling || this._cancellable.is_cancelled())
            return null;

        this._polling = true;
        try {
            const now = Date.now();
            if (GLib.get_monotonic_time() >= this._nextScan) {
                await this._scan(now);
                this._nextScan = GLib.get_monotonic_time() + SCAN_INTERVAL_MS * 1000;
            }

            let budget = POLL_BUDGET;
            const candidates = [...this._files.values()]
                .filter(log => log.needsRead(now))
                .sort((a, b) => b.listed.modified - a.listed.modified);
            for (const log of candidates) {
                if (budget <= 0 || this._cancellable.is_cancelled())
                    break;
                try {
                    budget -= await log.read(Math.min(budget, FILE_BUDGET), this._cancellable);
                } catch (error) {
                    if (!fileError(error))
                        throw error;
                    this._files.delete(log.file.get_path());
                }
            }

            if (this._cancellable.is_cancelled())
                return null;
            return summarizeLogs([...this._files.values()].map(log => log.summary), Date.now());
        } finally {
            this._polling = false;
        }
    }

    async _scan(now) {
        const found = new Map();
        for (const [agent, roots] of Object.entries(this._roots)) {
            const directories = [];
            for (const path of roots) {
                const file = Gio.File.new_for_path(path);
                try {
                    const info = await gio(file, 'query_info', 'standard::type,standard::is-symlink',
                        NOFOLLOW, GLib.PRIORITY_LOW, this._cancellable);
                    if (info.get_file_type() === Gio.FileType.DIRECTORY && !isSymlink(info))
                        directories.push({file, subagent: false});
                } catch (error) {
                    if (!fileError(error))
                        throw error;
                }
            }
            while (directories.length > 0 && !this._cancellable.is_cancelled()) {
                const {file, subagent} = directories.pop();
                await this._scanDirectory(file, (child, info) => {
                    if (isSymlink(info))
                        return;
                    const name = info.get_name();
                    if (info.get_file_type() === Gio.FileType.DIRECTORY) {
                        directories.push({file: child, subagent: subagent || name === 'subagents'});
                    } else if (regular(info) && name.endsWith('.jsonl')) {
                        const listed = version(info);
                        if (agent === 'claude' && listed.modified < startOfDay(now) - RECENT_MS)
                            return;
                        const key = child.get_path();
                        const log = this._files.get(key) ?? new WatchedLog(child, agent, subagent, listed);
                        log.listed = listed;
                        found.set(key, log);
                    }
                });
            }
        }
        if (!this._cancellable.is_cancelled())
            this._files = found;
    }

    async _scanDirectory(file, accept) {
        let enumerator;
        const priority = GLib.PRIORITY_LOW;
        try {
            enumerator = await gio(file, 'enumerate_children', ATTRIBUTES, NOFOLLOW, priority, this._cancellable);
            while (!this._cancellable.is_cancelled()) {
                const batch = await gio(enumerator, 'next_files', 64, priority, this._cancellable);
                if (batch.length === 0)
                    break;
                for (const info of batch)
                    accept(enumerator.get_child(info), info);
            }
        } catch (error) {
            if (!fileError(error))
                throw error;
        } finally {
            if (enumerator) {
                try {
                    await gio(enumerator, 'close', priority, null);
                } catch (error) {
                    if (!fileError(error))
                        throw error;
                }
            }
        }
    }
}
