///|
/// Deterministic node result cache policy with optional TTL in milliseconds.
pub struct CachePolicy[K, V] {
  ttl_ms : Int64
  entries : Map[K, (V, Int64)]
  mut hits : Int32
  mut misses : Int32
}

///|
/// Create a [`CachePolicy`]; `ttl_ms <= 0` means entries never expire.
pub fn[K : Eq + Hash, V] CachePolicy::new(
  ttl_ms~ : Int64 = 0,
) -> CachePolicy[K, V] {
  { ttl_ms, entries: Map([]), hits: 0, misses: 0, }
}

///|
/// Total cache hits recorded so far.
pub fn[K, V] CachePolicy::hits(self : CachePolicy[K, V]) -> Int32 {
  self.hits
}

///|
/// Total cache misses recorded so far.
pub fn[K, V] CachePolicy::misses(self : CachePolicy[K, V]) -> Int32 {
  self.misses
}

///|
/// Lookup `key` at timestamp `now_ms`, computing and caching via `compute` on a
/// miss or expiry.
pub fn[K : Eq + Hash, V] CachePolicy::get_or_compute(
  self : CachePolicy[K, V],
  key : K,
  now_ms : Int64,
  compute : () -> V,
) -> V {
  match self.entries.get(key) {
    Some((val, stored_at)) =>
      if self.ttl_ms <= 0L || now_ms - stored_at < self.ttl_ms {
        self.hits = self.hits + 1
        return val
      }
    None => ()
  }
  self.misses = self.misses + 1
  let val = compute()
  self.entries[key] = (val, now_ms)
  val
}

///|
/// Remove all cached entries and reset counters.
pub fn[K, V] CachePolicy::clear(self : CachePolicy[K, V]) -> Unit {
  self.entries.clear()
  self.hits = 0
  self.misses = 0
}
