
import * as core from "./ruby_core.js";
import * as lists from "./ruby_lists.js";

export const R = Object.freeze({ ...core, ...lists });
