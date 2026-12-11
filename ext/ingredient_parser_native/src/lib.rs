//! Ruby bindings of `ingredient_parser_core`: the classes of
//! `IngredientParser::Native`.
//!
//! Each module converts Ruby values to the core's types, calls the core, and
//! raises the core's errors as Ruby exceptions. Nothing here may panic.
#![expect(
    clippy::needless_pass_by_value,
    reason = "magnus converts Ruby arguments into owned values"
)]
#![expect(
    missing_docs,
    reason = "magnus::init generates the undocumented entry point Init_ingredient_parser_native"
)]

mod crf;
mod error;
mod features;
mod ffi;
mod foundation_foods;
mod pos;
mod usif;

use magnus::{Error, Ruby, prelude::*};

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    let native = ruby
        .define_module("IngredientParser")?
        .define_module("Native")?;
    crf::init(ruby, native)?;
    features::init(ruby, native)?;
    foundation_foods::init(ruby, native)?;
    pos::init(ruby, native)?;
    usif::init(ruby, native)?;
    Ok(())
}
