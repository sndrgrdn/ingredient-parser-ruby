//! Ruby exceptions for the core's errors.

use magnus::{Error, ExceptionClass, Ruby};

use ingredient_parser_core::crf::CrfError;
use ingredient_parser_core::foundation_foods::MatcherError;
use ingredient_parser_core::pos::PerceptronError;
use ingredient_parser_core::usif::UsifError;

/// A core error that maps to a Ruby exception class.
pub(crate) trait RubyException: std::error::Error {
    /// The class of the exception that reports the error.
    fn exception_class(&self, ruby: &Ruby) -> ExceptionClass;
}

impl RubyException for CrfError {
    fn exception_class(&self, ruby: &Ruby) -> ExceptionClass {
        ruby.exception_arg_error()
    }
}

impl RubyException for PerceptronError {
    fn exception_class(&self, ruby: &Ruby) -> ExceptionClass {
        ruby.exception_arg_error()
    }
}

impl RubyException for UsifError {
    fn exception_class(&self, ruby: &Ruby) -> ExceptionClass {
        ruby.exception_arg_error()
    }
}

impl RubyException for MatcherError {
    fn exception_class(&self, ruby: &Ruby) -> ExceptionClass {
        match self {
            Self::UnknownFdcToken(_) | Self::UnknownToken(_) | Self::UnknownFdcId(_) => {
                ruby.exception_key_error()
            }
            Self::TooFewFusedMatches => ruby.exception_index_error(),
            _ => ruby.exception_arg_error(),
        }
    }
}

/// Raises a core error as its Ruby exception.
pub(crate) trait OrRaise<T> {
    /// Converts the error into its Ruby exception.
    fn or_raise(self, ruby: &Ruby) -> Result<T, Error>;
}

impl<T, E: RubyException> OrRaise<T> for Result<T, E> {
    fn or_raise(self, ruby: &Ruby) -> Result<T, Error> {
        self.map_err(|error| Error::new(error.exception_class(ruby), error.to_string()))
    }
}

/// An `ArgumentError` for input the Ruby side passed in the wrong shape.
pub(crate) fn arg_error(ruby: &Ruby, message: impl Into<String>) -> Error {
    Error::new(ruby.exception_arg_error(), message.into())
}

/// A `TypeError` for input the Ruby side passed with the wrong class.
pub(crate) fn type_error(ruby: &Ruby, message: impl Into<String>) -> Error {
    Error::new(ruby.exception_type_error(), message.into())
}
