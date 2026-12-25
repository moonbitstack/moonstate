name = "moonbitstack/moonstate"

version = "0.3.1"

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
  "moonbitstack/moonjson@0.6.1",
  "moonbitstack/moondb@0.5.2",
  "moonbitstack/moontel@0.4.2",
  "moonbitstack/moonast@0.4.0",
  "moonbitstack/moonward@0.4.1",
  "moonbitstack/moonsync@0.3.1",
  "moonbitstack/moonfory@0.4.0",
  "moonbitstack/moondate@0.3.0",
  "moonbitlang/parser@0.4.9",
}
