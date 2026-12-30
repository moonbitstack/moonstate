///|
/// Detect nodes that have no static path to any terminal exit node (dead-end
/// cycles). Returns the names of trapped nodes; empty means every node can
/// statically reach an exit. Graphs with dynamic conditional branches are
/// treated conservatively and return `[]`.
pub fn[S, U] Builder::dead_end_cycles(self : Builder[S, U]) -> Array[String] {
  for _ in self.branches {
    return []
  }
  let can_exit : Map[String, Bool] = Map([])
  for name, _ in self.nodes {
    if self.is_terminal(name) {
      can_exit[name] = true
    }
  }
  let mut changed = true
  while changed {
    changed = false
    for from_to in self.edges {
      let (from, to) = from_to
      if can_exit.get(to).unwrap_or(false) &&
        !can_exit.get(from).unwrap_or(false) {
        can_exit[from] = true
        changed = true
      }
    }
    for join in self.joins {
      let (froms, to) = join
      if can_exit.get(to).unwrap_or(false) {
        for from in froms {
          if !can_exit.get(from).unwrap_or(false) {
            can_exit[from] = true
            changed = true
          }
        }
      }
    }
  }
  let trapped : Array[String] = []
  for name, _ in self.nodes {
    if !can_exit.get(name).unwrap_or(false) {
      trapped.push(name)
    }
  }
  trapped.sort_by((a, b) => a.lexical_compare(b))
  trapped
}
