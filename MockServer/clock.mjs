// Test helper for the self-checks. MOCK_SHIFT_MS moves this whole process's clock by that many milliseconds.
// The mock sets its games from the clock, and late in the evening the later ones fall on the next Central
// day, which a check's same-day cases cannot use; a check sets this for itself and for the server it starts,
// so it gives the same answer at any time of day. Nothing sets it in normal use.
const off = Number(process.env.MOCK_SHIFT_MS) || 0;
if (off) {
  const Real = Date;
  globalThis.Date = class extends Real {
    constructor(...a) { if (a.length === 0) super(Real.now() + off); else super(...a); }
    static now() { return Real.now() + off; }
  };
}
export const shiftMs = off;
