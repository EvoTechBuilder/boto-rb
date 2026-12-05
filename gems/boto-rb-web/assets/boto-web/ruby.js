// The R object the compiled code calls: Ruby semantics, from ruby_core.js and ruby_lists.js.

import * as core from "./ruby_core.js";
import * as lists from "./ruby_lists.js";

export const R = Object.freeze({ ...core, ...lists });
