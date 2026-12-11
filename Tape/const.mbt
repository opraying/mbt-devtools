///|
/// Widget kind 32: host chrome tab (NSToolbar / in-page Open).
pub const TAPE_WIDGET_KIND_CHROME_TAB : Int32 = 32

///|
/// Widget kind 33: navigation intent.
pub const TAPE_WIDGET_KIND_ROUTE : Int32 = 33

///|
/// Largest catch-up sample (8 s at 60 Hz).
pub const MAX_CATCH_UP : Int32 = 8 * 60

///|
/// Ring capacity in frames (~10 min at 60 Hz).
pub const TAPE_CAP : Int32 = 36000

///|
/// Touch float-word fix (1/128 px).
pub const TOUCH_FIX : Double = 128.0

///|
/// Largest coordinate a float contact word carries.
pub fn touch_max_coord() -> Double {
  (2097152.0 - 1.0) / TOUCH_FIX // (2**21 - 1) / 128
}
