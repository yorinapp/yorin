// The one entry point of ts-strip.js: sucrase's TypeScript transform as `__tsStrip.strip(code)`.
import { transform } from "sucrase";

globalThis.__tsStrip = {
  version: "sucrase 3.35.1",
  /** TypeScript → JavaScript: types, interfaces, enums (to objects), parameter properties, `as`, `!`, `satisfies`; class fields, optional chaining and `??` become plain ES2017. */
  strip: function (code) {
    return transform(String(code), { transforms: ["typescript"] }).code;
  },
};
