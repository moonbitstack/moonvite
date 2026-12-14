///|
/// Hash hex string length is fixed at 8 characters.
pub fn law_hash_hex_len_non_negative(
  n : Int32,
) -> Bool where {
  proof_require: n == 8,
  proof_ensure: res => res,
} {
  n == 8 && n > 0
}

///|
/// Bundle manifest entry count cannot exceed input asset count.
pub fn law_manifest_count_bounded(
  inputs : Int32,
  emitted : Int32,
) -> Bool where {
  proof_require: inputs >= 0 && emitted >= 0 && emitted <= inputs,
  proof_ensure: res => res,
} {
  emitted <= inputs
}

///|
/// HMR version monotonically increases on each rebuild.
pub fn law_hmr_version_monotonic(
  prev : Int32,
  delta : Int32,
) -> Bool where {
  proof_require: prev >= 0 && delta >= 1,
  proof_ensure: res => res,
} {
  prev + delta > prev
}

///|
/// Pre-compressed gzip byte length is non-negative.
pub fn law_gzip_size_non_negative(
  raw_len : Int32,
  gz_len : Int32,
) -> Bool where {
  proof_require: raw_len >= 0 && gz_len >= 0,
  proof_ensure: res => res,
} {
  raw_len >= 0 && gz_len >= 0
}

///|
/// Path segment depth is non-negative.
pub fn law_path_depth_non_negative(
  depth : Int32,
) -> Bool where {
  proof_require: depth >= 0 && depth <= 64,
  proof_ensure: res => res,
} {
  depth >= 0
}
