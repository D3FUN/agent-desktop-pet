export function equal(actual, expected) {
    const a = JSON.stringify(actual);
    const b = JSON.stringify(expected);
    if (a !== b)
        throw new Error(`Expected ${b}, got ${a}`);
}

export function check(value, message) {
    if (!value)
        throw new Error(message);
}

export async function test(name, run) {
    try {
        await run();
        console.log(`PASS ${name}`);
    } catch (error) {
        throw new Error(name, {cause: error});
    }
}
