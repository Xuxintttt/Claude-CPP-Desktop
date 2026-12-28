export const productName = "Claude C++";
export const shortName = "C++";

// Apply the display name to app-owned copy, after looking up the original
// localization key and before inserting names, paths and other user values.
// Keep command names, identifiers, real file names and links usable.
// The Somali suffixes "-ka" and "-kaaga" belong to the displayed name.
const brand = /(^|[^A-Za-z0-9_./\\@-])(Claude[- ]+)?Cage(?![A-Za-z0-9_/\\]|\.[A-Za-z0-9]|-(?!ka(?:aga)?\b)[A-Za-z0-9])/g;

export function productText(value) {
  if (typeof value !== "string" || !value.includes("Cage")) return value;
  return value.replace(brand, (_, prefix, full) => prefix + (full ? productName : shortName));
}
