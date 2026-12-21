name = "moonbitstack/moonstate"

version = "0.2.10"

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
  "moonbit",
]

description = "Durable state graphs for MoonBit: nodes, merging, checkpoints, interrupts and resume. No model in sight."

source = "src"

import {
  "moonbitlang/async@0.22.11",
  "moonbitstack/moonjson@0.5.5",
  "moonbitstack/moondb@0.4.6",
  "moonbitstack/moontel@0.3.8",
  "moonbitstack/moonast@0.3.3",
  "moonbitstack/moonward@0.3.6",
  "moonbitstack/moonsync@0.2.1",
  "moonbitstack/moonfory@0.2.4",
  "moonbitstack/moondate@0.2.3",
  "moonbitlang/parser@0.4.9",
}
