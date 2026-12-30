///|
/// An insert that replaces the row when its key is already there.
fn upsert_text(
  spec : @moondb.DialectSpec,
  table : String,
  columns : Array[String],
  keys : Array[String],
) -> String {
  let head = "INSERT INTO " +
    table +
    " (" +
    join_text(columns, ", ") +
    ") VALUES (" +
    placeholder_list(spec, columns.length()) +
    ")"
  let updates : Array[String] = []
  for column in columns {
    if !keys.contains(column) {
      updates.push(column)
    }
  }
  if is_mysql(spec) {
    head +
    " ON DUPLICATE KEY UPDATE " +
    join_text(updates.map(column => column + " = VALUES(" + column + ")"), ", ")
  } else {
    head +
    " ON CONFLICT (" +
    join_text(keys, ", ") +
    ") DO UPDATE SET " +
    join_text(updates.map(column => column + " = excluded." + column), ", ")
  }
}

///|
/// Every statement this package runs, built once for the dialect of the driver it
/// was given.
struct Statements {
  create : Array[String]
  put : String
  latest : String
  one : String
  writes : String
  put_write : String
  drop_checkpoints : String
  drop_writes : String
  item_get : String
  item_put : String
  item_delete : String
}

///|
/// The `SELECT` list of a checkpoint, in the order `decode_checkpoint` reads it.
let checkpoint_select : String = join_text(checkpoint_columns, ", ")

///|
fn statements_of(spec : @moondb.DialectSpec, names : Names) -> Statements {
  let checkpoint = names.checkpoint
  let write = names.write
  let item = names.item
  {
    create: create_statements(spec, names),
    put: upsert_text(spec, checkpoint, checkpoint_columns, ["thread", "id"]),
    latest: "SELECT " +
    checkpoint_select +
    " FROM " +
    checkpoint +
    " WHERE thread = " +
    spec.placeholder(1) +
    " ORDER BY seq DESC LIMIT 1",
    one: "SELECT " +
    checkpoint_select +
    " FROM " +
    checkpoint +
    " WHERE thread = " +
    spec.placeholder(1) +
    " AND id = " +
    spec.placeholder(2),
    writes: "SELECT task, steps FROM " +
    write +
    " WHERE thread = " +
    spec.placeholder(1) +
    " AND checkpoint = " +
    spec.placeholder(2) +
    " ORDER BY task",
    put_write: upsert_text(spec, write, write_columns, [
      "thread", "checkpoint", "task",
    ]),
    drop_checkpoints: "DELETE FROM " +
    checkpoint +
    " WHERE thread = " +
    spec.placeholder(1),
    drop_writes: "DELETE FROM " +
    write +
    " WHERE thread = " +
    spec.placeholder(1),
    item_get: "SELECT space, name, body FROM " +
    item +
    " WHERE space = " +
    spec.placeholder(1) +
    " AND name = " +
    spec.placeholder(2),
    item_put: upsert_text(spec, item, item_columns, ["space", "name"]),
    item_delete: "DELETE FROM " +
    item +
    " WHERE space = " +
    spec.placeholder(1) +
    " AND name = " +
    spec.placeholder(2),
  }
}

///|
/// The page of a thread's checkpoints.
fn list_text(
  spec : @moondb.DialectSpec,
  names : Names,
  before : Bool,
  limit : Int32?,
) -> String {
  let head = "SELECT " +
    checkpoint_select +
    " FROM " +
    names.checkpoint +
    " WHERE thread = " +
    spec.placeholder(1)
  let middle = if before { " AND id < " + spec.placeholder(2) } else { "" }
  let tail = match limit {
    Some(limit) => " ORDER BY seq DESC LIMIT " + limit.to_string()
    None => " ORDER BY seq DESC"
  }
  head + middle + tail
}

///|
/// The stored form of a namespace.
fn space_text(space : Array[String]) -> String {
  let out = StringBuilder()
  for part in space {
    out.write_string(encode_segment(part))
    out.write_char('\u{1f}')
  }
  out.to_string()
}

///|
fn encode_segment(part : String) -> String {
  let out = StringBuilder()
  for char in part {
    if char == '\u{1f}' || char == '\\' {
      out.write_char('\\')
    }
    out.write_char(char)
  }
  out.to_string()
}

///|
/// The inverse of `space_text`: the segments of a stored namespace.
fn space_parts(stored : String) -> Array[String] {
  let parts : Array[String] = []
  let current = StringBuilder()
  for char in stored {
    if char == '\u{1f}' {
      parts.push(current.to_string())
      current.reset()
    } else {
      current.write_char(char)
    }
  }
  parts.map(part => decode_segment(part))
}

///|
fn decode_segment(part : String) -> String {
  let out = StringBuilder()
  let mut escaped = false
  for char in part {
    if escaped {
      out.write_char(char)
      escaped = false
    } else if char == '\\' {
      escaped = true
    } else {
      out.write_char(char)
    }
  }
  out.to_string()
}

///|
/// The search over the store, narrowed by the space and optional text.
fn search_text(
  spec : @moondb.DialectSpec,
  names : Names,
  prefix : String,
  narrowed : Bool,
) -> String {
  let position = if is_postgres(spec) {
    "STRPOS(body, "
  } else {
    "INSTR(body, "
  }
  let text = if narrowed {
    " AND " + position + spec.placeholder(2) + ") > 0"
  } else {
    ""
  }
  "SELECT space, name, body FROM " +
  names.item +
  " WHERE SUBSTR(space, 1, " +
  prefix.length().to_string() +
  ") = " +
  spec.placeholder(1) +
  text +
  " ORDER BY updated DESC, name"
}
