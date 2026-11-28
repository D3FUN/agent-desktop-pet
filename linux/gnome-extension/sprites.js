export const COLUMNS = 16;
export const ROWS = 14;
export const PIXEL = 4;

const palette = {
    body: [0.851, 0.467, 0.341],
    light: [0.925, 0.592, 0.467],
    shade: [0.690, 0.357, 0.247],
    eyes: [0.102, 0.090, 0.086],
    dot: [0.24, 0.45, 0.86],
};

function makeFrame(paint) {
    const rects = [];
    const fill = (x, y, width, height, color = 'body') => rects.push({x, y, width, height, color});
    const body = (x, y, w, h) => {
        fill(x, y, w, h);
        fill(x, y, w, 1, 'light');
        fill(x, y + h - 1, w, 1, 'shade');
    };
    const columns = (xs, y, h, color) => xs.forEach(x => fill(x, y, 1, h, color));
    paint(fill, body, columns);
    return rects;
}

function standing(eyes, blink, feet) {
    return makeFrame((fill, body, columns) => {
        body(2, 5, 12, 7);
        fill(0, 8, 2, 2);
        fill(14, 8, 2, 2);
        columns(eyes, blink ? 8 : 7, blink ? 1 : 2, 'eyes');
        columns([3, 5, 10, 12], 12, feet ? 1 : 2);
        if (feet)
            columns(feet, 13, 1);
    });
}

const frames = {
    idle: standing([5, 10]),
    blink: standing([5, 10], true),
    walk1: standing([6, 11], false, [4, 6, 11, 13]),
    walk2: standing([6, 11], false, [2, 4, 9, 11]),
    jump: makeFrame((fill, body, columns) => {
        body(3, 3, 10, 8);
        fill(1, 4, 2, 2);
        fill(13, 4, 2, 2);
        columns([6, 10], 5, 2, 'eyes');
        columns([4, 6, 9, 11], 11, 1);
    }),
    fall: makeFrame((fill, body, columns) => {
        body(2, 4, 12, 7);
        fill(0, 2, 2, 3);
        fill(14, 2, 2, 3);
        columns([5, 10], 6, 2, 'eyes');
        columns([2, 4, 11, 13], 11, 2);
    }),
    land: makeFrame((fill, body, columns) => {
        body(1, 7, 14, 6);
        fill(0, 10, 1, 2);
        fill(15, 10, 1, 2);
        columns([5, 10], 9, 2, 'eyes');
        columns([3, 5, 10, 12], 13, 1);
    }),
};

export function drawPet(cr, {frame, facingRight, dots = 0}) {
    for (const {x, y, width, height, color} of frames[frame]) {
        cr.setSourceRGB(...palette[color]);
        cr.rectangle((facingRight ? x : COLUMNS - x - width) * PIXEL,
            y * PIXEL, width * PIXEL, height * PIXEL);
        cr.fill();
    }
    cr.setSourceRGB(...palette.dot);
    for (let i = 0; i < dots; i++)
        cr.rectangle((6 + i * 2) * PIXEL, 1 * PIXEL, PIXEL, PIXEL);
    cr.fill();
}
