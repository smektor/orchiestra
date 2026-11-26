# Agentic Development Environment

## 1. Overview

A configurable, multi-agent development environment designed to support the entire software development lifecycle — from initial research and planning to implementation and code review.

The system consists of two independent but interconnected workflows:

- **Planning & Research** — transforms user input and project context into validated implementation plans and tasks.
- **Implementation** — executes approved tasks through specialized agents, automated checks, and configurable code reviews.

The environment should be configurable per project, allowing different agents, models, tools, reviewers, hooks, and execution strategies.

---

# 2. Planning & Research Flow

### Workflow

```text
                  USER INPUT
               EXTERNAL ARTIFACTS
                       |
                       v
              [Planning Orchestrator]
                       |
          +------------+------------+
          |                         |
          v                         v
 [Requirements Analyst]     [Code Researcher]
          |                         |
          |                   Codebase Analysis
          |                   BaseMemory Research
          |                         |
          +------------+------------+
                       |
                       v
              [Planning Architect]
                       |
                       v
                 USER REVIEW
                       |
                User Approval
                       |
                       v
                [Task Designer]
                       |
                       v
                [Task Validator]
                       |
                 Validation
                       |
              +--------+--------+
              |                 |
             FAIL              PASS
              |                 |
              v                 v
        Task Revision     USER APPROVAL
                                |
                                v
                        PLANNING ARTIFACTS
                         (Epic + Tasks)
                                |
                                v
                         [Memory Manager]
                                |
                                v
                         BaseMemory Update
```

### Planning Agents

| Agent | Responsibility |
|---|---|
| Planning Orchestrator | Coordinates the planning workflow, manages agent execution and user approval stages. |
| Requirements Analyst | Analyzes user input, documents, external artifacts, and extracts requirements, assumptions, and constraints. |
| Code Researcher | Investigates the existing codebase and BaseMemory. Answers questions from other agents about the current implementation. |
| Planning Architect | Combines requirements and codebase research, evaluates solutions, identifies risks, and proposes implementation strategies. |
| Task Designer | Converts approved plans into structured epics and clear, actionable implementation tasks. |
| Task Validator | Verifies task completeness, clarity, consistency, dependencies, and implementation readiness. |
| Memory Manager | Reviews and updates project knowledge stored in BaseMemory. |

### Planning Session Reuse

Existing planning artifacts can be used as input for new planning sessions.

```text
EXISTING EPIC + TASKS
         |
         v
  NEW PLANNING SESSION
         |
         v
  RESEARCH + REASSESSMENT
         |
         v
  UPDATED EPIC + TASKS
         |
         v
    USER APPROVAL
```

This allows existing plans to be adapted when implementation reveals unexpected problems or new requirements.

---

# 3. Implementation Flow

### Workflow

```text
                IMPLEMENTATION SESSION
                          |
                          v
               [Implementation Orchestrator]
                          |
                          v
                    WORKFLOW STATE
                          |
                          v
                    TASK DISPATCH
                          |
                          v
                  [Task Implementer]
                          |
                          v
                  [Review Orchestrator]
                          |
                 +--------+--------+
                 |        |        |
                 v        v        v
              Review  Review   Review
              Agent 1 Agent 2  Agent N
                 |        |        |
                 +--------+--------+
                          |
                          v
                  REVIEW AGGREGATION
                          |
                          v
                 [Script / Hook Runner]
                          |
                          v
                  RESULT VALIDATION
                          |
                    +-----+-----+
                    |           |
                   PASS        FAIL
                    |           |
                    |           v
                    |      [Fix Agent]
                    |           |
                    |           v
                    |      Re-validation
                    |           |
                    +-----+-----+
                          |
                          v
                     NEXT TASK
                          |
                          v
                   EPIC COMPLETION
                          |
                          v
                 [Final Review Agents]
                          |
                          v
                  FINAL VALIDATION
                          |
                          v
                   [Memory Manager]
                          |
                          v
                  BaseMemory Update
```

### Implementation Agents

| Agent | Responsibility |
|---|---|
| Implementation Orchestrator | Manages the implementation workflow, workflow state, agent execution, task dispatching, hooks, scripts, and recovery. |
| Task Implementer | Implements one assigned task based on its specification and project context. |
| Review Orchestrator | Selects and launches appropriate review agents according to project configuration and task requirements. |
| Review Agents | Independently review code changes against specific criteria, such as architecture, security, performance, and code quality. |
| Fix Agent | Implements corrections based on review findings. Each review can have a dedicated fix agent. |
| Memory Manager | Updates project knowledge after successful implementation and validation. |

### Supporting Components

| Component | Responsibility |
|---|---|
| Script / Hook Runner | Executes tests, linting, builds, and other automated checks. |
| Log Analyzer | Analyzes execution logs and identifies failures. Can be part of the Implementation Orchestrator. |
| Workflow State | Stores execution progress, task statuses, agent results, decisions, and retry information. |

### Execution Rules

- The Implementation Orchestrator manages the entire epic but delegates individual tasks to specialized agents.
- Each task has an isolated execution context.
- Review agents are configurable per project and potentially per task.
- Script execution results and logs must be accessible to the orchestrator.
- Default limit: one implementation → review → fix cycle per task.
- A separate final review takes place after epic completion.
- Final review agents can differ from task-level reviewers.
- Workflow execution can be resumed or retriggered based on the persisted Workflow State.

---

# 4. Core Architecture

```text
                 PROJECT CONFIGURATION
                          |
                          v
                DEVELOPMENT ENVIRONMENT
                          |
              +-----------+-----------+
              |                       |
              v                       v
      PLANNING WORKFLOW       IMPLEMENTATION WORKFLOW
              |                       |
              +-----------+-----------+
                          |
              +-----------+-----------+
              |           |           |
              v           v           v
          AGENTS      WORKFLOW    HOOKS /
                      STATE       SCRIPTS
              |           |           |
              +-----------+-----------+
                          |
                 PROJECT KNOWLEDGE
                          |
                          v
                      BaseMemory
```

## 5. Core Components

### Project Configuration

Each project should have its own configuration defining:

- Available agents and their responsibilities.
- Agent models and execution parameters.
- Subagent definitions.
- Review strategies and review criteria.
- Hooks and scripts.
- Workflow rules and retry limits.
- BaseMemory configuration.
- Project-specific instructions.

### BaseMemory

Long-term project knowledge shared across planning and implementation sessions.

Stores:
- Architecture and technical decisions.
- Coding conventions and project guidelines.
- Important dependencies and relationships.
- Relevant implementation knowledge.

BaseMemory is configured independently per project.

### Workflow State

Persistent state of each planning or implementation workflow.

Stores:
- Current workflow stage.
- Epic and task statuses.
- Agent execution results.
- Review findings.
- Script and hook execution results.
- Decisions and approvals.
- Retry counters and execution history.

The Workflow State is the source of truth for process execution and recovery.

### Planning Artifacts

Markdown documents representing approved implementation plans.

Contain:
- Epic description and objectives.
- Implementation tasks.
- Acceptance criteria.
- Dependencies and execution order.
- Technical constraints and relevant context.

Artifacts can be reused as input for subsequent planning sessions.

---

# 6. Important Architectural Principles

1. **Project Isolation** — each project has independent configuration, instructions, and knowledge.
2. **Configurable Agents** — agent definitions and review strategies are not hardcoded into workflows.
3. **Separation of Responsibilities** — planning, implementation, review, and orchestration are separate responsibilities.
4. **Controlled Context** — agents receive only the context required for their specific task.
5. **Persistent Workflow State** — workflows can be resumed, modified, and retriggered independently of agent sessions.
6. **Human Approval** — users approve implementation plans before task execution.
7. **Bounded Execution** — retry limits prevent infinite implementation and review cycles.
8. **Validated Artifacts** — implementation tasks must be unambiguous, complete, and independently executable.

---

## 7. Technology Context

Initial tools and environment:

- **Claude Code** — primary agent execution environment.
- **MCP** — integration layer for external tools and project capabilities.
- **BaseMemory** — project knowledge management.
- **Herdr** — part of the agent orchestration/tooling environment.
- **Project-specific hooks and scripts** — automated execution and validation.

The architecture should avoid tight coupling to a specific agent runtime wherever possible.