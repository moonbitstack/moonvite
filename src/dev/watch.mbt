///|
/// Change category detected by `Watcher`.
#derive(Eq, @debug.Debug)
pub(all) enum WatchEvent {
  /// A new file appeared in the watched tree.
  Added(String)
  /// An existing file's content hash changed.
  Modified(String)
  /// A previously tracked file disappeared.
  Removed(String)
}

///|
fn is_ignored(
  path : String,
  ignore_globs : Array[String],
) -> Bool raise Refused {
  for pat in ignore_globs {
    let m = @moonglob.glob_match(pat, path) catch {
      e => raise Refused::PathViolation(Show::to_string(e))
    }
    if m {
      return true
    }
  }
  false
}

///|
fn walk_fs(
  fs : &@vfs.Fs,
  root : String,
  rel_prefix : String,
  ignore_globs : Array[String],
  out : Map[String, String],
) -> Unit raise Refused {
  let dir_path = if rel_prefix == "" {
    root
  } else if root == "" || root == "/" {
    rel_prefix
  } else {
    "\{root}/\{rel_prefix}"
  }
  let entries = fs.list(dir_path) catch {
    _ => raise Refused::FsError("failed to list directory: \{dir_path}")
  }
  for name in entries {
    let rel = if rel_prefix == "" { name } else { "\{rel_prefix}/\{name}" }
    if is_ignored(name, ignore_globs) || is_ignored(rel, ignore_globs) {
      continue
    }
    let full = if root == "/" || root == "" { rel } else { "\{root}/\{rel}" }
    let meta = fs.stat(full) catch {
      _ => raise Refused::FsError("failed to stat: \{full}")
    }
    match meta.kind {
      @vfs.Kind::File => {
        let data = fs.read(full) catch {
          _ => raise Refused::FsError("failed to read: \{full}")
        }
        out[rel] = @bundle.crc32_hex(data[:])
      }
      @vfs.Kind::Dir => walk_fs(fs, root, rel, ignore_globs, out)
    }
  }
}

///|
/// Recursively walks `root` in `fs` and returns a map from relative path to
/// the CRC-32 hex fingerprint of its contents, skipping names and paths matched
/// by `ignore_globs`.
pub fn snapshot_fs(
  fs : &@vfs.Fs,
  root : String,
  ignore_globs~ : Array[String] = [
    "**/.*", ".*", ".git", "target", ".mooncakes",
  ],
) -> Map[String, String] raise Refused {
  let out : Map[String, String] = Map([])
  walk_fs(fs, root, "", ignore_globs, out)
  out
}

///|
/// Returns the relative paths that were added, changed, or removed between two
/// snapshots.
pub fn diff_snapshots(
  prev : Map[String, String],
  next : Map[String, String],
) -> Array[String] {
  let changed : Array[String] = []
  for k, h in next {
    match prev.get(k) {
      Some(old_h) => if old_h != h { changed.push(k) }
      None => changed.push(k)
    }
  }
  for k, _ in prev {
    if !next.contains(k) {
      changed.push(k)
    }
  }
  changed
}

///|
/// Stateful recursive snapshot watcher that produces typed `WatchEvent` deltas
/// on each poll cycle.
pub struct Watcher {
  root : String
  ignore_globs : Array[String]
  mut prev : Map[String, String]
}

///|
/// Initializes a watcher from an initial snapshot of `root` over `fs`.
pub fn Watcher::new(
  fs : &@vfs.Fs,
  root : String,
  ignore_globs~ : Array[String] = [
    "**/.*", ".*", ".git", "target", ".mooncakes",
  ],
) -> Watcher raise Refused {
  let prev = snapshot_fs(fs, root, ignore_globs~)
  { root, ignore_globs, prev, }
}

///|
/// Scans `fs` and returns all `Added`, `Modified`, and `Removed` events since
/// the previous poll.
pub fn Watcher::poll(
  self : Watcher,
  fs : &@vfs.Fs,
) -> Array[WatchEvent] raise Refused {
  let next = snapshot_fs(fs, self.root, ignore_globs=self.ignore_globs)
  let events : Array[WatchEvent] = []
  for k, h in next {
    match self.prev.get(k) {
      Some(old_h) => if old_h != h { events.push(Modified(k)) }
      None => events.push(Added(k))
    }
  }
  for k, _ in self.prev {
    if !next.contains(k) {
      events.push(Removed(k))
    }
  }
  self.prev = next
  events
}
