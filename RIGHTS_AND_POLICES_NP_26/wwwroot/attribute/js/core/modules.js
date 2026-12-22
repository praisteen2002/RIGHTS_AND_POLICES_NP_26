// Switches of the Hierarchy Config source (app/js/core/modules.js) that the Attribute screen reads. The module registry itself
// (landing cards, routes) is the console's: Scripts/rp-hierarchy-config.js and Scripts/rp-attribute.js.

/** Options that are switched off for now. Set to true to bring one back; its code is kept. */
export const FEATURES = Object.freeze({
  // Hierarchy and Attribute Grouping: the Active / Inactive switch that decides which names can be chosen in the dropdowns.
  // While it is off, every saved grouping name can be chosen.
  groupingSelection: false,
});
