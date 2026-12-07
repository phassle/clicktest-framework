# The Target shuts down at 22:00 UTC

**Context.** The Target deallocated itself at 18:00 UTC every evening (`infra/azure/create-vm.sh`, `SHUTDOWN_TIME_UTC`). That suited a machine that only ran Click tests. Since [ADR 0013](0013-agent-on-the-target-over-ssh.md) the coding agent works on the Target, and a session can still be running at 18:00 ([#76](https://github.com/phassle/clicktest-framework/issues/76)).

**Decision.** The Target shuts down at 22:00 UTC, which is 23:00 Swedish winter time. `SHUTDOWN_TIME_UTC` defaults to `2200`, and the running Target's schedule is set to the same time. It is still a fixed time, and `az vm deallocate` still stops the machine sooner by hand.

**Why.** An evening session gets four more hours, with nothing new to build or operate. The owner decided this on 2026-12-07.

**What it costs.** On a day the machine is started and nobody stops it by hand, it runs up to four hours longer. The price per hour of a `Standard_D4s_v5` is not recorded here: it depends on the subscription and the Windows licence, and no figure was checked for this ADR. A stopped machine still costs only its disk.

**Rejected.**

- **Keep 18:00 UTC, and teach the agent to stop and push its work before it.** It costs the least, but it cuts every evening session short and adds a rule the agent must follow on time.
- **No fixed time: shut down when idle.** It fits the work best, but "idle" needs a definition and a watcher on the machine, and a mistake there leaves the machine running all night.
- **No fixed time: a start and stop control** ([#66](https://github.com/phassle/clicktest-framework/issues/66)). Parked; a forgotten machine would run until someone notices.

**Consequences.** A session that runs past 22:00 UTC is still cut off: the agent should push its work before then. If [#68](https://github.com/phassle/clicktest-framework/issues/68) is built, its poller works until 22:00 UTC instead of 18:00.
