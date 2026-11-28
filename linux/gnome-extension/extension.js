import GLib from 'gi://GLib';
import St from 'gi://St';

import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import * as PanelMenu from 'resource:///org/gnome/shell/ui/panelMenu.js';
import * as PopupMenu from 'resource:///org/gnome/shell/ui/popupMenu.js';

import {AgentLogWatcher} from './log-watcher.js';
import {PetPhysics} from './physics.js';
import {COLUMNS, drawPet, PIXEL, ROWS} from './sprites.js';

const WIDTH = COLUMNS * PIXEL;
const HEIGHT = ROWS * PIXEL;
const STATE_LABELS = {working: 'работает', ready: 'готово', none: 'нет данных'};
const NUMBER = new Intl.NumberFormat('ru-RU', {maximumFractionDigits: 1});

function recordAge(at, now) {
    const minutes = Math.floor(Math.max(0, now - at) / 60_000);
    if (minutes < 1)
        return 'меньше минуты назад';
    if (minutes < 60)
        return `${minutes} мин назад`;
    if (minutes < 1440)
        return `${Math.floor(minutes / 60)} ч назад`;
    return `${Math.floor(minutes / 1440)} дн назад`;
}

function quotaWindow(window, label, now) {
    if (!window)
        return null;
    if (window.minutes > 0) {
        label = window.minutes % 60 === 0
            ? `${window.minutes / 60} ч`
            : `${window.minutes} мин`;
    }
    const expired = window.resetsAt !== null && window.resetsAt <= now ? ' (сброс прошёл)' : '';
    return `${label} — использовано ${NUMBER.format(window.used)} %${expired}`;
}

export default class ClaudePet extends Extension {
    enable() {
        this._signals = [];
        this._physics = new PetPhysics();
        this._hidden = false;
        this._snapshot = null;

        try {
            this._createActor();
            this._createMenu();

            this._connect(Main.layoutManager, 'monitors-changed', () => this._syncWorkArea());
            this._connect(global.display, 'workareas-changed', () => this._syncWorkArea());
            this._syncWorkArea();

            this._lastFrame = GLib.get_monotonic_time();
            this._animationTimer = GLib.timeout_add(GLib.PRIORITY_DEFAULT, 33, () => this._animate());

            this._watcher = new AgentLogWatcher();
            this._pollTimer = GLib.timeout_add_seconds(GLib.PRIORITY_DEFAULT, 2, () => {
                void this._pollLogs();
                return GLib.SOURCE_CONTINUE;
            });
            void this._pollLogs();
        } catch (error) {
            this.disable();
            throw error;
        }
    }

    _connect(object, signal, handler) {
        this._signals.push([object, object.connect(signal, handler)]);
    }

    _createActor() {
        this._actor = new St.DrawingArea({
            name: 'agent-desktop-pet',
            width: WIDTH,
            height: HEIGHT,
            visible: false,
            reactive: false,
            can_focus: false,
        });
        this._connect(this._actor, 'repaint', actor => {
            const cr = actor.get_context();
            try {
                drawPet(cr, this._appearance ?? {frame: 'idle', facingRight: true});
            } finally {
                cr.$dispose();
            }
        });
        // Wayland picks reactive actors. The pet never participates in input or struts.
        Main.layoutManager.addChrome(this._actor, {affectsStruts: false});
    }

    _createMenu() {
        this._indicator = new PanelMenu.Button(0.5, 'Agent Desktop Pet');
        this._indicator.add_child(new St.Icon({
            icon_name: 'face-smile-symbolic',
            style_class: 'system-status-icon',
        }));

        const menu = this._indicator.menu;
        this._pauseItem = menu.addAction('Пауза', () => {
            this._physics.paused = !this._physics.paused;
            this._pauseItem.label.text = this._physics.paused ? 'Продолжить' : 'Пауза';
            this._updateJumpAction();
            this._render();
        });
        this._visibilityItem = menu.addAction('Скрыть питомца', () => {
            this._hidden = !this._hidden;
            this._visibilityItem.label.text = this._hidden ? 'Показать питомца' : 'Скрыть питомца';
            this._syncWorkArea();
        });
        this._jumpItem = menu.addAction('Прыжок', () => this._physics.jump());
        menu.addMenuItem(new PopupMenu.PopupSeparatorMenuItem());

        this._claudeState = this._addLabel('Claude Code — нет данных');
        this._claudeUsage = this._addLabel('Расход токенов за сегодня — нет данных');
        menu.addMenuItem(new PopupMenu.PopupSeparatorMenuItem());
        this._codexState = this._addLabel('Codex — нет данных');
        this._quotaAge = this._addLabel('Снимок квоты — нет данных');
        this._primaryQuota = this._addLabel('');
        this._secondaryQuota = this._addLabel('');
        this._primaryQuota.hide();
        this._secondaryQuota.hide();

        Main.panel.addToStatusArea(this.uuid, this._indicator);
    }

    _addLabel(text) {
        const item = new PopupMenu.PopupMenuItem(text, {reactive: false, can_focus: false});
        this._indicator.menu.addMenuItem(item);
        return item;
    }

    _updateJumpAction() {
        this._jumpItem.setSensitive(!this._hidden && !this._physics.paused && !!this._area);
    }

    _syncWorkArea() {
        const monitor = Main.layoutManager.primaryMonitor;
        this._area = monitor ? Main.layoutManager.getWorkAreaForMonitor(monitor.index) : null;
        if (this._area)
            this._physics.setRange(this._area.width - WIDTH);
        this._actor.visible = !!this._area && !this._hidden;
        this._updateJumpAction();
        this._render();
    }

    _animate() {
        const time = GLib.get_monotonic_time();
        const elapsed = (time - this._lastFrame) / 1_000_000;
        this._lastFrame = time;
        if (this._actor.visible) {
            this._physics.step(elapsed);
            this._render();
        }
        return GLib.SOURCE_CONTINUE;
    }

    _render() {
        if (!this._actor.visible)
            return;
        const pet = this._physics;
        const area = this._area;
        this._actor.set_position(Math.round(area.x + pet.x),
            Math.max(area.y, Math.round(area.y + area.height - HEIGHT - pet.height)));
        const frame = pet.frame;
        const facingRight = pet.facingRight;
        const working = this._snapshot?.claude.state === 'working' ||
            this._snapshot?.codex.state === 'working';
        const dots = working ? pet.thinkingDots : 0;
        if (this._appearance?.frame !== frame || this._appearance.facingRight !== facingRight ||
            this._appearance.dots !== dots) {
            this._appearance = {frame, facingRight, dots};
            this._actor.queue_repaint();
        }
    }

    async _pollLogs() {
        const watcher = this._watcher;
        try {
            const snapshot = await watcher.poll();
            if (!snapshot || this._watcher !== watcher)
                return;

            const recent = Date.now() - 30_000;
            const finished = ['claude', 'codex'].some(agent => {
                const previous = this._snapshot?.[agent];
                const next = snapshot[agent];
                return previous?.state === 'working' && next.state === 'ready' &&
                    next.completedAt > Math.max(previous.completedAt ?? -Infinity, recent);
            });
            this._snapshot = snapshot;
            this._updateStatus();
            if (finished && this._actor.visible)
                this._physics.jump();
            this._render();
        } catch {
            // Keep paths and log contents out of the shell journal.
            if (this._watcher === watcher)
                console.warn('Agent Desktop Pet: сбой чтения локальных журналов');
        }
    }

    _updateStatus() {
        const {claude, codex, usage, quota} = this._snapshot;
        const now = Date.now();
        this._claudeState.label.text = `Claude Code — ${STATE_LABELS[claude.state]}`;
        this._codexState.label.text = `Codex — ${STATE_LABELS[codex.state]}`;
        this._claudeUsage.label.text = usage
            ? `Сегодня ${NUMBER.format(usage.tokens)} токенов · чтение кэша ${NUMBER.format(usage.cacheRead)}`
            : 'Расход токенов за сегодня — нет данных';
        this._quotaAge.label.text = quota
            ? `Снимок квоты — ${recordAge(quota.at, now)}`
            : 'Снимок квоты — нет данных';
        this._setQuotaLabel(this._primaryQuota, quotaWindow(quota?.primary, 'Основное окно', now));
        this._setQuotaLabel(this._secondaryQuota, quotaWindow(quota?.secondary, 'Дополнительное окно', now));
    }

    _setQuotaLabel(item, text) {
        if (text)
            item.label.text = text;
        item.visible = text !== null;
    }

    disable() {
        for (const source of [this._animationTimer, this._pollTimer]) {
            if (source)
                GLib.Source.remove(source);
        }
        this._animationTimer = this._pollTimer = null;

        this._watcher?.stop();
        this._watcher = null;

        for (const [object, id] of this._signals ?? [])
            object.disconnect(id);
        this._signals = [];

        if (this._actor) {
            if (this._actor.get_parent())
                Main.layoutManager.removeChrome(this._actor);
            this._actor.destroy();
        }
        this._indicator?.destroy();

        this._actor = this._indicator = this._area = this._appearance = this._physics = this._snapshot = null;
        this._pauseItem = this._visibilityItem = this._jumpItem = null;
        this._claudeState = this._claudeUsage = this._codexState = this._quotaAge = null;
        this._primaryQuota = this._secondaryQuota = null;
    }
}
