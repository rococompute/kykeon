# Kernel behaviors to fix

These are behaviors of the shipping guest kernel in `unikernel/lx`. They apply to every application that boots on it: coding agents, gremlins, and the browser.

## The application runs at EL0, the personality at EL1

`lx_stubs.c` runs the unikernel at EL1 on Solo5's identity map. The application runs at EL0t, with `SP_EL0`, and its traps arrive through the lower-EL AArch64 vector. The guest's page tables grant EL0 access (AP=0b01) only to guest memory; the personality and the tender's identity map stay EL1-only, so a guest can no longer write unikernel memory or system registers such as `TTBR0`. An in-guest check, such as the network allow-list at `connect`, is still defense in depth for a cooperating program, but the inner boundary now holds against a hostile one. `lx_enter_space` refuses to return if the guest somehow changed its exception level.

A synchronous exception from the application (a system call, a data abort, an undefined instruction) returns from `lx_enter` into the personality. A fault in the personality itself takes another vector and reaches Solo5's panic. The VM ends. The tender can snapshot RAM and registers, and the first snapshot refuses a guest with a block device or a network. Every application guest has both, so a panicked VM cannot be restored to an earlier image.

A fault in one process stays in that process. A fault in the personality still ends the VM, and the tender has to keep a snapshot from before that fault, including guests that have a disk and a network.

## A thread that does not call the kernel stalls the guest

The HVT tender leaves the virtual timer masked. Nothing preempts a thread that spins without entering the personality. Guest threads otherwise run one at a time and switch only at a system call. Inject the timer interrupt and preempt from it.

## Processes still share the identity map

The main application stays on Solo5's identity map. Helper processes can have their own page tables, and those flush the TLB on every switch. A fork child copies a low page on its first write and a high page on its first touch, so until that copy it sees writes the parent makes later. Its own writes do not reach the parent. `vfork` and `posix_spawn` match the usual behavior. A child that forks again before `exec`, or a fork that cannot allocate the copy, still runs in the parent's memory for the wait.

The agent and browser kernels both add the EL0 split. The browser additionally carries private frames, and Chromium's zygote, user namespace, and PID namespaces run there. Renderer isolation is still short two kernel behaviors: the remaining low identity mappings are not owned by the process that uses them, and there are no network namespaces. A sandboxed child can still observe memory and traffic that a Linux network namespace would hide.

Give each process a table that names only its own frames. A fork child must not observe a parent write that happens after the fork. A network namespace must confine a child's sockets to that namespace.

## Signals stop at the parent

`SIGCHLD` is delivered to a parent that has a handler. A fatal signal sent to another process terminates that process. Other handlers in other processes do not run. Applications that signal a worker and wait for its handler, rather than for it to exit, do not get that wakeup.

## Calls applications already make are rejected

These return `ENOSYS`: `inotify_init1`, `membarrier`, `copy_file_range`, `pidfd_open`, `clone3`, and listening sockets. IPv6 works for v4-mapped addresses only. `AF_UNIX` returns `EAFNOSUPPORT`. The shell reports a missing program as "command not found" and runs nothing.

`inotify`, `pidfd_open`, and listening sockets are the ones current applications already use: an agent watching its own files, a process supervisor, and a development server. `membarrier` can be a no-op while the guest has one vCPU. The others can stay `ENOSYS` until an application fails without them.
