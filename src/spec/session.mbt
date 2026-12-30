///|
/// One task of a superstep, with its input state already decoded.
priv struct Queued[S] {
  node : String
  input : S?
}

///|
/// The engine's working copy of a thread: where the state is, what is queued for
/// the next superstep, and which checkpoint that superstep's writes belong to.
priv struct Session[S, U] {
  graph : Graph[S, U]
  thread : String
  on : async (Event[S, U]) -> Unit
  executor : &Executor
  saver : &Saver?
  merge : (S, U) -> S
  limit : Int32
  clock : () -> Int64
  mut state : S
  mut pending : Array[Queued[S]]
  mut step : Int32
  mut seq : Int32
  mut current : String
  mut parent : String?
  resumed : Bool
  answer : Json?
  mut replay : Map[String, Array[Json]]
  mut customs : Map[String, Array[Json]]
  replay_writes : Array[TaskWrite]
  cancelled : Ref[Bool]
  stop_before : Array[String]
}

///|
async fn save(saver : &Saver, checkpoint : Checkpoint) -> Unit raise GraphError {
  saver.put(checkpoint) catch {
    error => raise GraphError::Backend(reason="saver: " + error_text(error))
  }
}

///|
async fn note_writes(
  saver : &Saver,
  thread : String,
  id : String,
  task : String,
  values : Array[Json],
) -> Unit raise GraphError {
  saver.put_writes(thread, id, task, values) catch {
    error => raise GraphError::Backend(reason="saver: " + error_text(error))
  }
}

///|
async fn load_latest(
  saver : &Saver,
  thread : String,
) -> Checkpoint? raise GraphError {
  saver.get(thread) catch {
    error => raise GraphError::Backend(reason="saver: " + error_text(error))
  }
}

///|
async fn load_history(
  saver : &Saver,
  thread : String,
  limit? : Int32,
) -> Array[Checkpoint] raise GraphError {
  saver.list(thread, limit?) catch {
    error => raise GraphError::Backend(reason="saver: " + error_text(error))
  }
}

///|
async fn execute(
  executor : &Executor,
  works : Array[Work],
) -> Array[Done] raise GraphError {
  executor.each(works) catch {
    error => raise GraphError::Backend(reason="executor: " + error_text(error))
  }
}

///|
async fn[S, U] report(
  on : async (Event[S, U]) -> Unit,
  event : Event[S, U],
) -> Unit raise GraphError {
  on(event) catch {
    error => raise GraphError::Backend(reason="stream: " + error_text(error))
  }
}

///|
async fn[S] route_from(
  route : async (S) -> Array[String],
  state : S,
) -> Array[String] raise GraphError {
  route(state) catch {
    error => raise GraphError::Backend(reason="branch: " + error_text(error))
  }
}

///|
async fn pause(ms : Int32) -> Unit raise GraphError {
  let sleeper : async (Int32) -> Unit = ms => @async.sleep(ms)
  sleeper(ms) catch {
    error =>
      raise GraphError::Backend(reason="retry delay: " + error_text(error))
  }
}

///|
fn pad6(n : Int32) -> String {
  let text = n.to_string()
  let zeros = StringBuilder()
  for i = text.length(); i < 6; i = i + 1 {
    zeros.write_char('0')
  }
  zeros.to_string() + text
}

///|
fn task_key(step : Int32, index : Int32, node : String) -> String {
  step.to_string() + ":" + index.to_string() + ":" + node
}

///|
fn writes_map(writes : Array[TaskWrite]) -> Map[String, Array[Json]] {
  let map : Map[String, Array[Json]] = Map([])
  for write in writes {
    map[write.task] = write.values
  }
  map
}

///|
fn[S : @json.ToJson, U] Session::checkpoint(
  self : Session[S, U],
  id : String,
  seq : Int32,
  interrupt : Json?,
) -> Checkpoint {
  let pending : Array[Pending] = []
  for task in self.pending {
    pending.push({
      node: task.node,
      input: match task.input {
        Some(state) => Some(@json.to_json(state))
        None => None
      },
    })
  }
  {
    thread: self.thread,
    id,
    parent: self.parent,
    seq,
    step: self.step,
    state: @json.to_json(self.state),
    pending,
    interrupt,
    created_at: (self.clock)(),
    writes: None,
  }
}

///|
fn[S : @json.ToJson, U : @json.ToJson] Session::work(
  self : Session[S, U],
  index : Int32,
  attempt : Int32,
) -> Work {
  let task = self.pending[index]
  let spec = self.graph.nodes.get(task.node).unwrap()
  let input = match task.input {
    Some(state) => state
    None => self.state
  }
  let key = task_key(self.step, index, task.node)
  let buffer = match self.customs.get(key) {
    Some(buffer) => buffer
    None => {
      let buffer : Array[Json] = []
      self.customs[key] = buffer
      buffer
    }
  }
  let run = {
    thread: self.thread,
    step: self.step,
    checkpoint: self.current,
    answer: self.answer,
    store: self.graph.store,
    saver: self.saver,
    cancelled: self.cancelled,
    emit: fn(value) { buffer.push(value) },
    writes: self.replay_writes,
  }
  {
    graph: self.graph.name,
    node: task.node,
    thread: self.thread,
    step: self.step,
    attempt,
    input: fn() { @json.to_json(input) },
    run: async fn() {
      let steps = (spec.run)(input, run)
      steps.map(step => step.encode())
    },
  }
}

///|
fn[S, U] asks_to_stop(steps : Array[Step[S, U]]) -> Bool {
  for step in steps {
    match step {
      Interrupt(_) => return true
      _ => ()
    }
  }
  false
}

///|
fn[S] push_planned(next : Array[Queued[S]], node : String) -> Unit {
  for task in next {
    if task.node == node && task.input is None {
      return
    }
  }
  next.push({ node, input: None, })
}

///|
fn[S] has_planned(next : Array[Queued[S]], node : String) -> Bool {
  for task in next {
    if task.node == node {
      return true
    }
  }
  false
}
