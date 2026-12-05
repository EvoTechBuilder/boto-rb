
import * as core from "./ruby/core.js";
import * as lists from "./ruby/lists.js";

export const R = Object.freeze({ ...core, ...lists });
