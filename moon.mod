name = "moonbitstack/moonstate"

version = "0.5.0"

readme = "README.md"

repository = "https://github.com/moonbitstack/moonstate"

license = "Apache-2.0"

keywords = [
  "state-graph",
  "graph",
  "graph-engine",
  "workflow",
  "workflow-engine",
  "state-machine",
  "superstep",
  "checkpoint",
  "checkpointing",
  "checkpoint-conformance",
  "conformance",
  "durable-execution",
  "resume",
  "interrupt",
  "human-in-the-loop",
  "time-travel",
  "fan-out",
  "send",
  "subgraph",
  "executor",
  "pregel",
  "langgraph",
  "agent",
  "orchestration",
  "json",
  "sql-checkpoint",
  "checkpoint-saver",
  "sqlite",
  "postgres",
  "postgresql",
  "mysql",
  "mariadb",
  "database",
  "durable-workflow",
  "opentelemetry",
  "otel",
  "otel-tracing",
  "tracing",
  "observability",
]

description = "Durable state graphs for MoonBit: nodes, merging, checkpoints, interrupts and resume. No model in sight."

source = "src"

import {
  "moonbitlang/async@0.22.11",
  "moonbitstack/moonjson@0.8.0",
  "moonbitstack/moondb@0.6.0",
  "moonbitstack/moontel@0.6.0",
  "moonbitstack/moonast@0.6.0",
  "moonbitstack/moonward@0.5.0",
  "moonbitstack/moonknob@0.5.0",
  "moonbitstack/mooncrdt@0.3.0",
  "moonbitstack/moonsync@0.4.0",
  "moonbitstack/moonfory@0.5.0",
  "moonbitstack/moondate@0.6.0",
  "moonbitlang/parser@0.4.9",
}
