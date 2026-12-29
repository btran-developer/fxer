const TWELFTHS = [0, 1, 3, 6, 9, 11, 12];

/** The height of the water, `hour` hours after low tide. High tide is six hours later. */
export function heightAt(hour, low, high) {
  const before = Math.min(Math.floor(hour), 5);
  const steps = TWELFTHS[before] + (hour - before) * (TWELFTHS[before + 1] - TWELFTHS[before]);
  return low + (steps / 12) * (high - low);
}
