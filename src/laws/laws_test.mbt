///|
test "laws hold on their stated domains" {
  assert_true(@laws.law_hash_hex_len_non_negative(8))
  assert_false(@laws.law_hash_hex_len_non_negative(7))
  assert_true(@laws.law_manifest_count_bounded(5, 3))
  assert_true(@laws.law_manifest_count_bounded(0, 0))
  assert_false(@laws.law_manifest_count_bounded(2, 3))
  assert_true(@laws.law_hmr_version_monotonic(0, 1))
  assert_true(@laws.law_hmr_version_monotonic(41, 1))
  assert_true(@laws.law_gzip_size_non_negative(100, 42))
  assert_false(@laws.law_gzip_size_non_negative(-1, 42))
  assert_true(@laws.law_path_depth_non_negative(0))
  assert_true(@laws.law_path_depth_non_negative(64))
  assert_false(@laws.law_path_depth_non_negative(-3))
}
