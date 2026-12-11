//! Scores of the uSIF ranker of foundation foods: the cosine distance between a
//! query's unit vector and the unique unit vectors of the FDC ingredients.

use thiserror::Error;

use crate::{EMBEDDING_DIM, partial_order};

/// A unit vector of the embedding space, rounded to `f32` as NumPy stores it.
pub type UnitVector = [f32; EMBEDDING_DIM];

/// Invalid input to [`UsifIndex`].
#[derive(Debug, Clone, PartialEq, Eq, Error)]
pub enum UsifError {
    /// The flattened vectors do not split into 35-dimensional rows.
    #[error("vectors must be 35-dimensional")]
    VectorDimension,
    /// A row points at a unique vector that does not exist.
    #[error("row_to_unique refers to a missing vector")]
    MissingVector,
    /// The query vector does not have 35 elements.
    #[error("unit must be 35-dimensional")]
    UnitDimension,
}

/// The rows of an index that can reach the top k, each with its exact score.
#[derive(Debug, Clone, Default, PartialEq)]
pub struct ScoredRows {
    /// Row numbers, in ascending order.
    pub rows: Vec<usize>,
    /// The score of each row in `rows`; lower is better.
    pub scores: Vec<f64>,
}

/// The unique unit vectors of the FDC ingredients and the unique vector of each
/// FDC row, as `FoundationFoods::USIF#build_vector_index` keeps them.
#[derive(Debug, Clone, Default)]
pub struct UsifIndex {
    vectors: Vec<UnitVector>,
    row_to_unique: Vec<usize>,
}

impl UsifIndex {
    /// Builds an index from flattened `f64` unit vectors, rounded to `f32`.
    ///
    /// # Errors
    ///
    /// Returns an error when `vectors` is not a whole number of 35-dimensional
    /// rows, or when `row_to_unique` refers to a row past its end.
    pub fn new(vectors: &[f64], row_to_unique: Vec<usize>) -> Result<Self, UsifError> {
        let (rows, rest) = vectors.as_chunks::<EMBEDDING_DIM>();
        if !rest.is_empty() {
            return Err(UsifError::VectorDimension);
        }
        let vectors = rows.iter().map(|row| row.map(|v| v as f32)).collect();
        Self::from_unit_vectors(vectors, row_to_unique)
    }

    /// Builds an index from unit vectors that are already rounded to `f32`.
    ///
    /// # Errors
    ///
    /// Returns an error when `row_to_unique` refers to a row past the end of
    /// `vectors`.
    pub fn from_unit_vectors(
        vectors: Vec<UnitVector>,
        row_to_unique: Vec<usize>,
    ) -> Result<Self, UsifError> {
        if row_to_unique.iter().any(|&unique| unique >= vectors.len()) {
            return Err(UsifError::MissingVector);
        }
        Ok(Self {
            vectors,
            row_to_unique,
        })
    }

    /// Builds an index whose `row_to_unique` its caller built from `vectors`.
    pub(crate) fn from_unique(vectors: Vec<UnitVector>, row_to_unique: Vec<usize>) -> Self {
        debug_assert!(row_to_unique.iter().all(|&unique| unique < vectors.len()));
        Self {
            vectors,
            row_to_unique,
        }
    }

    /// Number of FDC rows in the index.
    #[must_use]
    pub fn rows(&self) -> usize {
        self.row_to_unique.len()
    }

    /// One minus the `f64` dot product of each unique vector with `unit`: a
    /// lower bound and an upper bound within `error_bound` of the exact score.
    ///
    /// # Errors
    ///
    /// Returns an error when `unit` does not have 35 elements.
    pub fn approximate_scores(&self, unit: &[f64]) -> Result<Vec<f64>, UsifError> {
        Ok(self.approximate(as_unit(unit)?))
    }

    /// The rows whose approximate score can reach the `top_k`, with their exact
    /// `f32` scores, as `FoundationFoods::USIF#scores_near_top_k` computes them.
    ///
    /// # Errors
    ///
    /// Returns an error when `unit` does not have 35 elements.
    pub fn scores_near_top_k(
        &self,
        unit: &[f64],
        top_k: usize,
        error_bound: f64,
    ) -> Result<ScoredRows, UsifError> {
        Ok(self.scores_near_top_k_of(as_unit(unit)?, top_k, error_bound))
    }

    pub(crate) fn scores_near_top_k_of(
        &self,
        unit: &[f64; EMBEDDING_DIM],
        top_k: usize,
        error_bound: f64,
    ) -> ScoredRows {
        let k = top_k.min(self.row_to_unique.len());
        if k == 0 {
            return ScoredRows::default();
        }
        let approximate = self.approximate(unit);
        let by_row: Vec<f64> = self.row_to_unique.iter().map(|&u| approximate[u]).collect();
        let mut sorted = by_row.clone();
        sorted.select_nth_unstable_by(k - 1, |a, b| partial_order(*a, *b));
        let limit = sorted[k - 1] + 2.0 * error_bound;

        let x = unit.map(|v| v as f32);
        let mut exact: Vec<Option<f64>> = vec![None; approximate.len()];
        let mut candidates = ScoredRows::default();
        for (row, (&score, &unique)) in by_row.iter().zip(&self.row_to_unique).enumerate() {
            if score > limit {
                continue;
            }
            let value = *exact[unique]
                .get_or_insert_with(|| f64::from(1.0 - sgemv_row(&self.vectors[unique], &x)));
            candidates.rows.push(row);
            candidates.scores.push(value);
        }
        candidates
    }

    fn approximate(&self, x: &[f64; EMBEDDING_DIM]) -> Vec<f64> {
        self.vectors
            .iter()
            .map(|row| {
                // A sequential f64 sum from the first product, as the Ruby code sums.
                let mut acc = f64::from(row[0]) * x[0];
                for (&r, &v) in row.iter().zip(x).skip(1) {
                    acc += f64::from(r) * v;
                }
                1.0 - acc
            })
            .collect()
    }
}

fn as_unit(unit: &[f64]) -> Result<&[f64; EMBEDDING_DIM], UsifError> {
    unit.try_into().map_err(|_| UsifError::UnitDimension)
}

/// One row of Accelerate's `cblas_sgemv` on 35 columns: its partial sums, in the
/// order Accelerate adds them.
fn sgemv_row(row: &UnitVector, x: &UnitVector) -> f32 {
    let mut p = [0f32; EMBEDDING_DIM];
    for (product, (&a, &b)) in p.iter_mut().zip(row.iter().zip(x)) {
        *product = a * b;
    }
    let head = [p[0] + p[32], p[1] + p[33], p[2] + p[34]];
    let mut l = [0f32; 16];
    for (k, lane) in l.iter_mut().enumerate() {
        *lane = (if k < 3 { head[k] } else { p[k] }) + p[k + 16];
    }
    let pairs = [
        l[0] + l[8],
        l[4] + l[12],
        l[1] + l[9],
        l[5] + l[13],
        l[2] + l[10],
        l[6] + l[14],
        l[3] + l[11],
        l[7] + l[15],
    ];
    let c = [
        pairs[0] + pairs[1],
        pairs[2] + pairs[3],
        pairs[4] + pairs[5],
        pairs[6] + pairs[7],
    ];
    ((c[0] + c[1]) + c[2]) + c[3]
}

#[cfg(test)]
mod tests {
    use super::*;

    fn basis(i: usize) -> Vec<f64> {
        let mut v = vec![0.0; EMBEDDING_DIM];
        v[i] = 1.0;
        v
    }

    #[test]
    fn rejects_vectors_of_the_wrong_dimension() {
        assert_eq!(
            UsifIndex::new(&[0.0; 34], vec![]).err(),
            Some(UsifError::VectorDimension)
        );
        assert_eq!(
            UsifIndex::new(&basis(0), vec![1]).err(),
            Some(UsifError::MissingVector)
        );
        let index = UsifIndex::new(&basis(0), vec![0]).unwrap();
        assert_eq!(
            index.approximate_scores(&[1.0; 3]),
            Err(UsifError::UnitDimension)
        );
    }

    #[test]
    fn scores_orthogonal_and_equal_vectors() {
        let vectors = [basis(0), basis(1)].concat();
        let index = UsifIndex::new(&vectors, vec![0, 1, 0]).unwrap();
        assert_eq!(index.approximate_scores(&basis(0)).unwrap(), [0.0, 1.0]);
        let near = index.scores_near_top_k(&basis(0), 1, 1e-5).unwrap();
        assert_eq!(near.rows, [0, 2]);
        assert_eq!(near.scores, [0.0, 0.0]);
    }

    #[test]
    fn keeps_every_row_within_the_error_bound_of_the_top_k() {
        let vectors = [basis(0), basis(1)].concat();
        let index = UsifIndex::new(&vectors, vec![1, 0]).unwrap();
        let all = index.scores_near_top_k(&basis(0), 1, 1.0).unwrap();
        assert_eq!(all.rows, [0, 1]);
        assert_eq!(all.scores, [1.0, 0.0]);
        assert_eq!(
            index.scores_near_top_k(&basis(0), 0, 1.0).unwrap(),
            ScoredRows::default()
        );
    }

    #[test]
    fn sums_like_accelerate_sgemv() {
        // A product order that a sequential f32 sum rounds differently.
        let mut row = [1.0f32; EMBEDDING_DIM];
        row[0] = 1.0e8;
        row[32] = -1.0e8;
        let x = [1.0f32; EMBEDDING_DIM];
        let sequential: f32 = row.iter().zip(&x).map(|(a, b)| a * b).sum();
        assert_eq!(sgemv_row(&row, &x), 33.0);
        assert_ne!(sequential, 33.0);
    }
}
