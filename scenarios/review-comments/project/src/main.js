import { canEnter } from "./entry.js";
import { shown } from "./format.js";
import { heightAt } from "./tide.js";

const draught = 1.8;

for (let hour = 0; hour <= 6; hour++) {
  const height = heightAt(hour, 0.6, 4.2);
  console.log(`${hour} h  ${shown(height)}  ${canEnter(height, draught) ? "open" : "closed"}`);
}
