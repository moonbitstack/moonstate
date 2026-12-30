///|
/// Join `parts` with `separator`, without a trailing separator.
fn join_text(parts : Array[String], separator : String) -> String {
  let out = StringBuilder()
  for index, part in parts {
    if index > 0 {
      out.write_string(separator)
    }
    out.write_string(part)
  }
  out.to_string()
}

///|
fn is_mysql(spec : @moondb.DialectSpec) -> Bool {
  spec.name == "mysql" || spec.name == "mariadb" || spec.name == "tidb"
}

///|
fn is_postgres(spec : @moondb.DialectSpec) -> Bool {
  spec.name == "postgres" || spec.name == "cockroachdb"
}

///|
/// The bound-parameter spelling for `count` values, in order.
fn placeholder_list(spec : @moondb.DialectSpec, count : Int32) -> String {
  let parts : Array[String] = []
  for index = 0; index < count; index = index + 1 {
    parts.push(spec.placeholder(index + 1))
  }
  join_text(parts, ", ")
}

///|
/// `VARCHAR` lengths that keep every primary key inside MySQL's 3072-byte index
/// limit once the column is utf8mb4.
let thread_type : String = "VARCHAR(255)"

///|
let id_type : String = "VARCHAR(64)"

///|
let task_type : String = "VARCHAR(255)"

///|
let space_type : String = "VARCHAR(512)"

///|
let name_type : String = "VARCHAR(192)"

///|
/// The columns of a checkpoint row, in the order `put` binds them.
let checkpoint_columns : Array[String] = [
  "thread", "id", "parent", "seq", "step", "state", "pending", "interrupt", "created_at",
]

///|
/// The columns of a write row.
let write_columns : Array[String] = ["thread", "checkpoint", "task", "steps"]

///|
/// The columns of a store row.
let item_columns : Array[String] = ["space", "name", "body", "updated"]

///|
/// Build the ddl for the checkpoint table.
fn create_checkpoint(spec : @moondb.DialectSpec, table : String) -> String {
  let key_clause = if is_mysql(spec) {
    ",\n  KEY " + table + "_by_seq (thread, seq)"
  } else {
    ""
  }
  "CREATE TABLE IF NOT EXISTS " +
  table +
  " (\n" +
  "  thread " +
  thread_type +
  " NOT NULL,\n" +
  "  id " +
  id_type +
  " NOT NULL,\n" +
  "  parent " +
  id_type +
  ",\n" +
  "  seq BIGINT NOT NULL,\n" +
  "  step BIGINT NOT NULL,\n" +
  "  state TEXT NOT NULL,\n" +
  "  pending TEXT NOT NULL,\n" +
  "  interrupt TEXT,\n" +
  "  created_at BIGINT NOT NULL,\n" +
  "  PRIMARY KEY (thread, id)" +
  key_clause +
  "\n)"
}

///|
fn create_index(spec : @moondb.DialectSpec, table : String) -> String? {
  if is_mysql(spec) {
    None
  } else {
    Some(
      "CREATE INDEX IF NOT EXISTS " +
      table +
      "_by_seq ON " +
      table +
      " (thread, seq)",
    )
  }
}

///|
fn create_write(table : String) -> String {
  "CREATE TABLE IF NOT EXISTS " +
  table +
  " (\n" +
  "  thread " +
  thread_type +
  " NOT NULL,\n" +
  "  checkpoint " +
  id_type +
  " NOT NULL,\n" +
  "  task " +
  task_type +
  " NOT NULL,\n" +
  "  steps TEXT NOT NULL,\n" +
  "  PRIMARY KEY (thread, checkpoint, task)\n)"
}

///|
fn create_item(spec : @moondb.DialectSpec, table : String) -> String {
  let key_clause = if is_mysql(spec) {
    ",\n  KEY " + table + "_by_time (updated)"
  } else {
    ""
  }
  "CREATE TABLE IF NOT EXISTS " +
  table +
  " (\n" +
  "  space " +
  space_type +
  " NOT NULL,\n" +
  "  name " +
  name_type +
  " NOT NULL,\n" +
  "  body TEXT NOT NULL,\n" +
  "  updated BIGINT NOT NULL,\n" +
  "  PRIMARY KEY (space, name)" +
  key_clause +
  "\n)"
}

///|
/// The ddl of a fresh database, in the order it has to run.
fn create_statements(
  spec : @moondb.DialectSpec,
  names : Names,
) -> Array[String] {
  let statements = [
    create_checkpoint(spec, names.checkpoint),
    create_write(names.write),
    create_item(spec, names.item),
  ]
  for index in [create_index(spec, names.checkpoint)] {
    match index {
      Some(statement) => statements.push(statement)
      None => ()
    }
  }
  statements
}
