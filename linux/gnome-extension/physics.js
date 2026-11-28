const WALK_SPEED = 60;
const GRAVITY = 2200;
const JUMP_SPEED = 620;
const BLINK_INTERVAL = 3.3;
const BLINK_DURATION = 0.18;
const LAND_DURATION = 0.12;

export class PetPhysics {
    x = 0;
    height = 0;
    facingRight = true;
    paused = false;
    _range = 0;
    _velocity = 0;
    _time = 0;
    _landing = 0;

    setRange(range) {
        this._range = Math.max(0, range);
        this.x = Math.min(this.x, this._range);
    }

    jump() {
        if (this.paused || this.height > 0 || this._velocity > 0)
            return false;
        this._landing = 0;
        this._velocity = JUMP_SPEED;
        return true;
    }

    step(seconds) {
        const dt = Math.min(Math.max(seconds, 0), 0.1);
        this._time = (this._time + dt) % 132;
        if (this.paused)
            return;

        if (this.height > 0 || this._velocity > 0) {
            this.height += this._velocity * dt - GRAVITY * dt * dt / 2;
            this._velocity -= GRAVITY * dt;
            if (this.height <= 0) {
                this.height = 0;
                this._velocity = 0;
                this._landing = LAND_DURATION;
            }
        } else if (this._landing > 0) {
            this._landing = Math.max(0, this._landing - dt);
        } else if (this._range > 0) {
            const next = this.x + (this.facingRight ? 1 : -1) * WALK_SPEED * dt;
            this.x = Math.max(0, Math.min(this._range, next));
            if (next <= 0 || next >= this._range)
                this.facingRight = next <= 0;
        }
    }

    get frame() {
        const blink = this._time % BLINK_INTERVAL < BLINK_DURATION;
        if (this.paused)
            return blink ? 'blink' : 'idle';
        if (this.height > 0 || this._velocity > 0)
            return this._velocity > 0 ? 'jump' : 'fall';
        if (this._landing > 0)
            return 'land';
        if (blink)
            return 'blink';
        if (this._range === 0)
            return 'idle';
        return Math.floor(this._time * 8) % 2 === 0 ? 'walk1' : 'walk2';
    }

    get thinkingDots() {
        return 1 + Math.floor(this._time * 2.5) % 3;
    }
}
