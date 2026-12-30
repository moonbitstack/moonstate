///|
/// Conflict-free distributed long-term memory store backed by
/// `@mooncrdt/state.LwwMap` and hybrid logical clocks (`Hlc`).
pub struct CrdtStore {
  replica : @crdtspec.ReplicaId
  mut hlc : @crdtspec.Hlc
  clock : () -> UInt64
  mut items : @crdtstate.LwwMap[String, @moonstate.Item]
  mut vv : @crdtspec.VersionVector
}

///|
/// Construct a new replica-scoped [`CrdtStore`].
pub fn CrdtStore::new(replica~ : String, clock? : () -> UInt64) -> CrdtStore {
  let id = @crdtspec.ReplicaId::new(replica)
  {
    replica: id,
    hlc: @crdtspec.Hlc::new(id),
    clock: clock.unwrap_or(() => 0UL),
    items: @crdtstate.LwwMap::new(),
    vv: @crdtspec.VersionVector::new(),
  }
}

///|
/// Return this store's replica identifier.
pub fn CrdtStore::replica(self : CrdtStore) -> @crdtspec.ReplicaId {
  self.replica
}

///|
/// Return this store's current causal version vector.
pub fn CrdtStore::version(self : CrdtStore) -> @crdtspec.VersionVector {
  self.vv
}

///|
fn CrdtStore::tick(self : CrdtStore) -> @crdtspec.Hlc {
  self.hlc = self.hlc.tick((self.clock)())
  let _ = self.vv.increment(self.replica)
  self.hlc
}

///|
fn encode_part(part : String) -> String {
  let out = StringBuilder()
  for ch in part {
    if ch == '\u{1f}' || ch == '\\' {
      out.write_char('\\')
    }
    out.write_char(ch)
  }
  out.to_string()
}

///|
fn space_prefix(space : Array[String]) -> String {
  let out = StringBuilder()
  for part in space {
    out.write_string(encode_part(part))
    out.write_char('\u{1f}')
  }
  out.to_string()
}

///|
fn item_key(space : Array[String], key : String) -> String {
  space_prefix(space) + "\u{1e}" + key
}

///|
fn matches_filter(item : @moonstate.Item, filter : Map[String, Json]) -> Bool {
  guard item.value is Object(fields) else { return filter.is_empty() }
  for name, wanted in filter {
    match fields.get(name) {
      Some(actual) => if actual != wanted { return false }
      None => return false
    }
  }
  true
}

///|
/// Merge all items and causal metadata from `other`.
pub fn CrdtStore::sync_from(self : CrdtStore, other : CrdtStore) -> Unit {
  self.items = self.items.merge(other.items)
  self.vv = self.vv.merge(other.vv)
  self.hlc = self.hlc.receive(other.hlc, (self.clock)())
}

///|
pub impl @moonstate.Store for CrdtStore with fn get(self, space, key) -> @moonstate.Item? raise {
  self.items.get(item_key(space, key))
}

///|
pub impl @moonstate.Store for CrdtStore with fn put(self, space, key, value) -> Unit raise {
  let ts = self.tick()
  let item = @moonstate.Item::{ space, key, value, }
  self.items.put(item_key(space, key), item, ts)
}

///|
pub impl @moonstate.Store for CrdtStore with fn delete(self, space, key) -> Unit raise {
  let ts = self.tick()
  self.items.delete(item_key(space, key), ts)
}

///|
pub impl @moonstate.Store for CrdtStore with fn search(
  self,
  space,
  query?,
  filter?,
  limit?,
) -> Array[@moonstate.Item] raise {
  let prefix = space_prefix(space)
  let wanted = limit.unwrap_or(10)
  let found : Array[@moonstate.Item] = []
  for key, item in self.items.iter2() {
    if !key.has_prefix(prefix) {
      continue
    }
    match query {
      Some(q) => if !@moonjson.dumps(item.value).contains(q) { continue }
      None => ()
    }
    match filter {
      Some(f) => if !matches_filter(item, f) { continue }
      None => ()
    }
    found.push(item)
  }
  found.sort_by((a, b) => a.key.compare(b.key))
  if found.length() > wanted && wanted >= 0 {
    found[:wanted].to_owned()
  } else {
    found
  }
}

///|
pub extend CrdtStore with @moonstate.Store::{get, put, delete, search}
