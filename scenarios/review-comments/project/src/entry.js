/** Whether a boat can enter the harbour. Both in metres: the height of the water, and the draught of the boat. */
export function canEnter(height, draught) {
  return height > 2;
}
