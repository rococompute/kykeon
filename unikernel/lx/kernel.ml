(* The Linux personality: processes, threads, file descriptors and the
   system-call table. Policies are migrating to Soma; guest-machine and Lwt
   operations are interpreted by native adapters inside the unikernel.

   Scheduling is cooperative at system-call granularity: a guest thread runs
   (Guest.enter) until it traps; the trap is handled by an Lwt promise.  A
   blocking call (futex wait, read on an empty tty, wait4, a pending dummy
   shell action) just leaves that thread's promise pending while every other
   thread, timer and network flow keeps going.  That is how asynchronous
   actions are handled: an action is a promise, and the agent's process is
   parked on it without blocking the VM. *)

open Lwt.Infix

let src = Logs.Src.create "lx" ~doc:"Linux personality"

module Log = (val Logs.src_log src : Logs.LOG)

module Policy = Kernel_policy
module Dispatch = Kernel_syscall
module Abi = Kernel_abi
module Descriptor = Kernel_descriptor
module Descriptor_runtime = Kernel_descriptor
module Clone = Kernel_clone
module Lifecycle = Kernel_lifecycle
module Lifecycle_runtime = Kernel_lifecycle
module Process = Kernel_process
module Image = Kernel_image
let image_memory =
  Kernel_machine_provider.build_image_memory Kernel_exec_provider.elf_error
    Guest.raw_memmove Guest.space_new Guest.space_free
module Memory = Kernel_memory
module Memory_runtime = Kernel_memory
module Mapping = Kernel_mapping
module Mapping_runtime = Kernel_mapping
module Vector = Kernel_vector
module Transport = Kernel_transport
module Transport_runtime = Kernel_transport
module Io = Kernel_io
module Io_runtime = Kernel_io
module Socket = Kernel_socket
module Socket_memory = Kernel_socket_runtime
module Signal = Kernel_signal
let signal_memory =
  Kernel_signal_provider.memory Guest.get Guest.set Guest.get_u32 Guest.get_u64
    Guest.memset Guest.set_u32 Guest.set_u64 Guest.memmove

let trace = Kernel_runtime_slots.tracing ()
let ( let* ) = Lwt.bind

(* errno *)
include Kernel_public_object

(* ---------------- time ---------------- *)

let (mono_ns, real_s), sleep_ns = Kernel_root_base.clocks

(* ---------------- open file objects ---------------- *)

include Kernel_objects.Layout

let mkobj = Kernel_public_object.mkobj

(* ---------------- processes and threads ---------------- *)

include Kernel_proc_layout.Layout

let process_owned = Kernel_proc_layout.process_owned

let { Kernel_initial_state.procs; next_pid; changed; notify; console_tty; syscalls;
      action_hook; init_exit; init_exit_u; init_pid } = Kernel_initial_state.initial

(* ---------------- helpers ---------------- *)

let reg, set_reg = Kernel_root_base.registers
let u32 = Policy.u32
let s32 = Policy.s32

let process_fields = Kernel_process_access.fields
let get_fd = process_fields.live_fd

let close_descriptor_flow =
  Kernel_flow_provider.async_close Kernel_flow_runtime.native_operators

let descriptor_effects_factory =
  Kernel_descriptor_api.configured close_descriptor_flow notify
    (fun () -> assert false) (fun () -> assert false)
let descriptor_effects, (fd_effects, (alloc_fd, (install_fd, (obj_open, (obj_close, (close_fd, close_cloexec)))))) =
  Kernel_descriptor_api.make descriptor_effects_factory (fun _ -> assert false)

let pipe_cap = Policy.pipe_capacity

(* MAP_SHARED file mappings: the same (file, range) always maps to the same
   guest memory, so several mappers (SQLite's WAL index, one per connection)
   see each other's stores.  write(2) on the file is mirrored into them. *)
let shared_maps : (int, (int * int * int) list) Hashtbl.t = Hashtbl.create 8 (* ino -> (foff, len, addr) *)

module Sysio = Kernel_sysio
module Sysio_runtime = Kernel_sysio
let shared_ranges, (shared_lookup, (sysio_mirror_effects, shared_mirror_write)) =
  Kernel_shared_maps.shared shared_maps Guest.poke

(* Live object fields and native table observation; readiness policy is Source. *)
let readiness_effects =
  Kernel_ready_native.assemble Kernel_event_providers.readiness_classifier mono_ns
let poll_obj o = Kernel_ready.poll_obj readiness_effects o
let ready_mask o mask = Kernel_ready.mask_for readiness_effects o mask
let gen_of o = Kernel_ready.gen_of readiness_effects o
let epi_events e = Kernel_ready.epi_events readiness_effects e

let deliverable th = Kernel_wait_root.signal_reader th
let wait_alive, set_wait_interrupt = Kernel_wait_root.native_fields

let wait_effects =
  Kernel_wait_root.wait_setup wait_alive deliverable mono_ns
    Lwt_condition.wait changed sleep_ns Lwt.pick
let wait_until ?deadline th condition =
  Kernel_wait_root.wait_until wait_effects ?deadline th condition

let (apply_abi_writes, ts_ns), (write_ts, uname_buf) = Kernel_root_base.abi

(* ---------------- read / write on objects ---------------- *)

let tty_write t s = Tty.write t s

module Object_io=Kernel_object_io
module Object_io_runtime=Kernel_object_io
(* BEGIN SOMA GENERATED KERNEL IO ASSEMBLY *)
let (object_io_native, (io_source, (io_effects, (queue_transport_write, (transport_effects, (object_io_effects, (obj_read, (obj_write, sock_send)))))))) =
  let module Checked : sig
    (* Generated from soma/kernel_io_root.soma and its checked .exp; do not edit. *)

    type __ = Obj.t


    val __soma_brand_unit0 : < >


    val __soma_brand_bool : < >


    val __soma_brand_nat : < >


    val __soma_brand_option : < >


    val __soma_brand_prod : < >


    val __soma_brand_list : < >


    val __soma_brand_promise : < >


    val __soma_brand_deferred : < >


    val __soma_brand_reference : < >


    val __soma_brand_exception_value : < >


    val __soma_brand_ascii : < >


    val __soma_brand_string : < >


    val __soma_brand_callback : < >


    val __soma_brand_vector : < >


    val __soma_brand_text_buffer : < >


    val __soma_brand_table : < >


    val __soma_brand_triple : < >


    val __soma_brand_progress : < >


    val __soma_brand_program : < >
    val __soma_brand_entry : < >

    type thread =
      Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread

    type terminal = Tty.t

    type flow = Net.flow

    type pipe =
      Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe

    type obj =
      Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj

    type okind =
      Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind

    type sock =
      Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock

    type flow0 =
      Soma_algebraic_87999d82b553a903a47cc06ad08bbea7c3f58491a24443649ec6469e50dbbc1c.flow

    type t =
      Soma_algebraic_87999d82b553a903a47cc06ad08bbea7c3f58491a24443649ec6469e50dbbc1c.t

    type observed = Kernel_object_io.observed_source

    type io_action = Kernel_io.io_action

    type 'a transport_action = 'a Kernel_transport.transport_action

    type net = Net.t

    type ('o, 't, 'p, 'k, 's, 'b, 'f, 'n, 'a, 'j) intrinsics =
      ('o, 't, 'p, 'k, 's, 'b, 'f, 'n, 'a, 'j) Kernel_object_io.intrinsics

    type 'p reply =
      'p Soma_variant_a4e5c39cb42f85e6915d4e2a9f191f129b212ac95e0053576e330d547a5d6ca5.t

    type effects = Kernel_io.effects

    type effects0 = Kernel_transport.effects

    type operators = Kernel_flow_runtime.operators

    type ('thread, 'receiver, 'io) io_factory =
      ('thread, 'receiver, 'io) Soma_callable_1d8acb79347ce2f88a1de8ee01a3a9f9573686beb9edeb8c9c2ff2d13137cbd9.t

    type io_source = Kernel_io.io_source

    type object_signature =
      (unit -> Uint63.t) -> (unit -> bool) -> (obj, terminal, pipe, okind, sock,
      Soma_effect.text_buffer, flow, net, io_action, Uint63.t transport_action)
      intrinsics

    val object_entry : (unit, object_signature) Soma_effect.callback

    type io_signature =
      (Uint63.t -> bool) -> (Uint63.t -> Uint63.t -> string -> unit) -> (Uint63.t
      -> string) -> (unit -> Soma_effect.text_buffer) -> (Uint63.t -> (unit ->
      unit option) -> unit reply Soma_handles.promise) -> (unit -> unit option)
      -> (unit reply -> bool) -> (unit -> Uint63.t) -> (unit -> unit) -> (unit ->
      Uint63.t Soma_handles.promise) -> (unit -> Uint63.t) -> (unit -> bool) ->
      (unit -> unit) -> (unit -> string) -> (unit -> string option) -> obj ->
      (string, Uint63.t Soma_handles.promise) Soma_effect.callback -> (unit,
      Uint63.t Soma_handles.promise) Soma_effect.callback -> effects

    val io_entry : (unit, io_signature) Soma_effect.callback

    type transport_signature =
      (Uint63.t -> string) -> (sock -> string -> (bool, unit)
      Soma_effect.callback -> unit) -> (unit -> unit) -> (unit -> unit) -> sock
      -> t option -> effects0

    val transport_entry : (unit, transport_signature) Soma_effect.callback

    type queue_signature =
      operators -> (unit -> unit) -> sock -> string -> (bool, unit)
      Soma_effect.callback -> unit

    val queue_entry : (unit, queue_signature) Soma_effect.callback

    type intrinsics_type =
      (obj, terminal, pipe, okind, sock, Soma_effect.text_buffer, flow, net,
      io_action, Uint63.t transport_action) intrinsics

    type io_effects_type = effects

    type transport_effects_type = effects0

    type mirror_type = Uint63.t -> Uint63.t -> string -> unit

    val mirror_value : (unit, mirror_type) Soma_effect.callback

    type random_type = Uint63.t -> string

    val random_value : (unit, random_type) Soma_effect.callback

    type on_wait_type = unit reply -> bool

    val on_wait_value : (unit, on_wait_type) Soma_effect.callback

    type clock_type = unit -> Uint63.t

    val clock_value : (unit, clock_type) Soma_effect.callback

    type notify_type = unit -> unit

    val notify_value : (unit, notify_type) Soma_effect.callback

    type operators_type = operators

    val operators_value : (unit, operators_type) Soma_effect.callback

    type object_word_type = unit -> Uint63.t

    val object_word_factory :
      (unit, unit -> object_word_type) Soma_effect.callback

    type object_bool_type = unit -> bool

    val object_bool_factory :
      (unit, unit -> object_bool_type) Soma_effect.callback

    type invalid_async_type = unit -> Uint63.t Soma_handles.promise

    val invalid_async_factory :
      (unit, unit -> invalid_async_type) Soma_effect.callback

    type invalid_word_type = unit -> Uint63.t

    val invalid_word_factory :
      (unit, unit -> invalid_word_type) Soma_effect.callback

    type invalid_bool_type = unit -> bool

    val invalid_bool_factory :
      (unit, unit -> invalid_bool_type) Soma_effect.callback

    type invalid_unit_type = unit -> unit

    val invalid_unit_factory :
      (unit, unit -> invalid_unit_type) Soma_effect.callback

    type invalid_string_type = unit -> string

    val invalid_string_factory :
      (unit, unit -> invalid_string_type) Soma_effect.callback

    type invalid_packet_type = unit -> string option

    val invalid_packet_factory :
      (unit, unit -> invalid_packet_type) Soma_effect.callback

    type queue_invalid_type = unit -> unit

    val queue_invalid_factory :
      (unit, unit -> queue_invalid_type) Soma_effect.callback

    type transport_invalid_type = unit -> unit

    val transport_invalid_factory :
      (unit, unit -> transport_invalid_type) Soma_effect.callback

    val shared_value :
      (unit, (Uint63.t, (Uint63.t, Uint63.t, Uint63.t) Soma_effect.triple list)
      Soma_effect.table) Soma_effect.callback

    val member :
      (unit, (Uint63.t, (Uint63.t, Uint63.t, Uint63.t) Soma_effect.triple list)
      Soma_effect.table -> Uint63.t -> bool) Soma_effect.callback

    val buffer_entry :
      (unit, intrinsics_type -> bool -> obj -> Soma_effect.text_buffer)
      Soma_effect.callback

    val ready_entry :
      (unit, intrinsics_type -> bool -> obj -> unit option) Soma_effect.callback

    val observe_entry :
      (unit, intrinsics_type -> bool -> obj -> observed) Soma_effect.callback

    val source_entry : (unit, observed -> io_source) Soma_effect.callback

    type wait_call =
      Soma_callable_4263fedd7d5bc41aa9696f9dd06548df1216827bfcf7d2b9a067611595c22b96.t

    val wait_value : (unit, wait_call) Soma_effect.callback

    val invoke_wait :
      (unit, wait_call -> Uint63.t option -> thread -> (unit -> unit option) ->
      unit reply Soma_handles.promise) Soma_effect.callback

    type source_call =
      Soma_callable_a5873fda5e0bbbcbd357ec946f2ca7917431f346893d48952dd16ff28f50b4e3.t

    val label_source :
      (bool -> obj -> io_source, source_call) Soma_effect.callback

    val label_io :
      (thread -> obj -> bool -> (string, Uint63.t Soma_handles.promise)
      Soma_effect.callback -> (unit, Uint63.t Soma_handles.promise)
      Soma_effect.callback -> io_effects_type, (thread, obj, io_effects_type)
      io_factory) Soma_effect.callback

    type memory = Kernel_io.memory

    val zero_value :
      (unit, Uint63.t -> Uint63.t -> Uint63.t -> unit) Soma_effect.callback

    val poke_value : (unit, Uint63.t -> string -> unit) Soma_effect.callback

    val store_value : (unit, Uint63.t -> Uint63.t -> unit) Soma_effect.callback

    val memory_entry :
      (unit, (Uint63.t -> Uint63.t -> Uint63.t -> unit) -> (Uint63.t -> string ->
      unit) -> (Uint63.t -> Uint63.t -> unit) -> memory) Soma_effect.callback

    val perform_entry :
      (unit, memory -> io_effects_type -> io_action -> Uint63.t
      Soma_handles.promise) Soma_effect.callback

    val transport_perform :
      (unit, transport_effects_type -> Uint63.t transport_action -> Uint63.t)
      Soma_effect.callback

    type ('o, 't, 'p, 'k, 's, 'b, 'f, 'n, 'a, 'j, 'th, 'i, 'r) object_effects =
      ('o, 't, 'p, 'k, 's, 'b, 'f, 'n, 'a, 'j, 'th, 'i, 'r) Kernel_object_io.effects

    val effects_entry :
      (unit, intrinsics_type -> (thread, obj, io_effects_type) io_factory ->
      (io_effects_type -> io_action -> Uint63.t Soma_handles.promise) -> (sock ->
      t option -> transport_effects_type) -> (transport_effects_type -> Uint63.t
      transport_action -> Uint63.t) -> (obj, terminal, pipe, okind, sock,
      Soma_effect.text_buffer, flow0, t, io_action, Uint63.t transport_action,
      thread, io_effects_type, transport_effects_type) object_effects)
      Soma_effect.callback

    val read_entry :
      (unit, (obj, terminal, pipe, okind, sock, Soma_effect.text_buffer, flow0,
      t, io_action, Uint63.t transport_action, thread, io_effects_type,
      transport_effects_type) object_effects -> thread -> obj -> Uint63.t ->
      Uint63.t -> Uint63.t Soma_handles.promise) Soma_effect.callback

    val write_entry :
      (unit, (obj, terminal, pipe, okind, sock, Soma_effect.text_buffer, flow0,
      t, io_action, Uint63.t transport_action, thread, io_effects_type,
      transport_effects_type) object_effects -> thread -> obj -> string ->
      Uint63.t Soma_handles.promise) Soma_effect.callback

    val send_entry :
      (unit, (obj, terminal, pipe, okind, sock, Soma_effect.text_buffer, flow0,
      t, io_action, Uint63.t transport_action, thread, io_effects_type,
      transport_effects_type) object_effects -> thread -> sock -> obj -> string
      -> (string * Uint63.t) option -> Uint63.t Soma_handles.promise)
      Soma_effect.callback

    val body :
      ((obj, terminal, pipe, okind, sock, Soma_effect.text_buffer, flow, net,
      io_action, Uint63.t transport_action) intrinsics * (source_call * ((thread,
      obj, io_effects_type) io_factory * ((sock -> string -> (bool, unit)
      Soma_effect.callback -> unit) * ((sock -> t option -> effects0) * ((obj,
      terminal, pipe, okind, sock, Soma_effect.text_buffer, flow0, t, io_action,
      Uint63.t transport_action, thread, io_effects_type, transport_effects_type)
      object_effects * ((thread -> obj -> Uint63.t -> Uint63.t -> Uint63.t
      Soma_handles.promise) * ((thread -> obj -> string -> Uint63.t
      Soma_handles.promise) * (thread -> sock -> obj -> string ->
      (string * Uint63.t) option -> Uint63.t Soma_handles.promise)))))))))
      Soma_effect.entry

    val soma_main :
      unit -> ((obj, terminal, pipe, okind, sock, Soma_effect.text_buffer, flow,
      net, io_action, Uint63.t transport_action)
      intrinsics * (source_call * ((thread, obj, io_effects_type)
      io_factory * ((sock -> string -> (bool, unit) Soma_effect.callback ->
      unit) * ((sock -> t option -> effects0) * ((obj, terminal, pipe, okind,
      sock, Soma_effect.text_buffer, flow0, t, io_action, Uint63.t
      transport_action, thread, io_effects_type, transport_effects_type)
      object_effects * ((thread -> obj -> Uint63.t -> Uint63.t -> Uint63.t
      Soma_handles.promise) * ((thread -> obj -> string -> Uint63.t
      Soma_handles.promise) * (thread -> sock -> obj -> string ->
      (string * Uint63.t) option -> Uint63.t Soma_handles.promise)))))))))
      Soma_effect.entry

  end = struct
    module Kernel_io_root_bindings = struct
      (* Generated by Soma (toplevel/somaOcamlBindings.ml). *)
      (* Each value that a .definition declares, at its declared type. *)

      (* native process_wait_protocol.inspect *)
      let soma_native_70726f636573735f776169745f70726f746f636f6c_696e7370656374 : 'p. (('p) Soma_variant_a4e5c39cb42f85e6915d4e2a9f191f129b212ac95e0053576e330d547a5d6ca5.t) -> (('p, (unit, (unit, unit) result) result) result) =
        fun a0 -> match a0 with | `Ok payload -> Stdlib.Ok (payload) | `Dead -> Stdlib.Error (Stdlib.Ok (())) | `Intr -> Stdlib.Error (Stdlib.Error (Stdlib.Ok (()))) | `Timeout -> Stdlib.Error (Stdlib.Error (Stdlib.Error (())))

      (* native kernel_transport_provider_primitives.send_datagram *)
      let soma_native_6b65726e656c5f7472616e73706f72745f70726f76696465725f7072696d697469766573_73656e645f646174616772616d : ((Soma_callable_714300227b73df841acd54593a92b7d0bc50d49aa5d182909fc93a9612163145.t) * ((Uint63.t) * ((string) * ((Uint63.t) * (string))))) -> (unit Soma_handles.promise) =
        fun (a0, (a1, (a2, (a3, a4)))) -> a0 ~src_port:a1 a2 a3 a4

      (* native kernel_transport_provider_primitives.add *)
      let soma_native_6b65726e656c5f7472616e73706f72745f70726f76696465725f7072696d697469766573_616464 : (unit) -> ((string * Uint63.t * string) -> ((string * Uint63.t * string)) Queue.t -> unit) =
        fun a0 -> Queue.add

      (* native kernel_transport_provider_primitives.get *)
      let soma_native_6b65726e656c5f7472616e73706f72745f70726f76696465725f7072696d697469766573_676574 : (unit) -> (string -> Uint63.t -> char) =
        fun a0 -> String.get

      (* native kernel_transport_provider_primitives.code *)
      let soma_native_6b65726e656c5f7472616e73706f72745f70726f76696465725f7072696d697469766573_636f6465 : (unit) -> (char -> Uint63.t) =
        fun a0 -> Char.code

      (* native kernel_transport_provider_primitives.port *)
      let soma_native_6b65726e656c5f7472616e73706f72745f70726f76696465725f7072696d697469766573_706f7274 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> Uint63.t) =
        fun a0 -> (fun (record : Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) -> record.Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.lport)

      (* native kernel_transport_provider_primitives.async *)
      let soma_native_6b65726e656c5f7472616e73706f72745f70726f76696465725f7072696d697469766573_6173796e63 : (unit) -> ((unit, unit Soma_handles.promise) Soma_effect.callback -> unit) =
        fun a0 -> Lwt.async

      (* native kernel_transport_provider_primitives.build *)
      let soma_native_6b65726e656c5f7472616e73706f72745f70726f76696465725f7072696d697469766573_6275696c64 : (unit) -> ((string -> Uint63.t -> bool) -> (unit -> Uint63.t) -> (unit -> Uint63.t) -> (Kernel_transport.transport_field -> Uint63.t -> unit) -> (Uint63.t -> unit) -> (Uint63.t -> string -> Uint63.t -> string -> unit) -> (string -> (bool, unit) Soma_effect.callback -> unit) -> (string -> Uint63.t -> string -> unit) -> (unit -> unit) -> Kernel_transport.effects) =
        fun a0 -> Kernel_transport.build_effects

      (* native kernel_transport_provider_primitives.generation *)
      let soma_native_6b65726e656c5f7472616e73706f72745f70726f76696465725f7072696d697469766573_67656e65726174696f6e : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> Uint63.t) =
        fun a0 -> (fun (record : Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) -> record.Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sgen)

      (* native kernel_transport_provider_primitives.perform *)
      let soma_native_6b65726e656c5f7472616e73706f72745f70726f76696465725f7072696d697469766573_706572666f726d : (unit) -> (Kernel_transport.effects -> (unit) Kernel_transport.transport_action -> unit) =
        fun a0 -> Kernel_transport.perform

      (* native kernel_transport_provider_primitives.dereference *)
      let soma_native_6b65726e656c5f7472616e73706f72745f70726f76696465725f7072696d697469766573_64657265666572656e6365 : (unit) -> ((string -> Uint63.t -> bool) Soma_handles.reference -> string -> Uint63.t -> bool) =
        fun a0 -> Stdlib.( ! )

      (* native kernel_transport_provider_primitives.set_generation *)
      let soma_native_6b65726e656c5f7472616e73706f72745f70726f76696465725f7072696d697469766573_7365745f67656e65726174696f6e : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> Uint63.t -> unit) =
        fun a0 -> (fun (record : Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) value -> record.Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sgen <- value)

      (* native kernel_transport_provider_primitives.listen *)
      let soma_native_6b65726e656c5f7472616e73706f72745f70726f76696465725f7072696d697469766573_6c697374656e : (unit) -> (Soma_algebraic_87999d82b553a903a47cc06ad08bbea7c3f58491a24443649ec6469e50dbbc1c.t -> Uint63.t -> (string -> Uint63.t -> string -> unit) -> unit) =
        fun a0 -> (fun (record : Soma_algebraic_87999d82b553a903a47cc06ad08bbea7c3f58491a24443649ec6469e50dbbc1c.t) -> record.Soma_algebraic_87999d82b553a903a47cc06ad08bbea7c3f58491a24443649ec6469e50dbbc1c.udp_listen)

      (* native kernel_transport_provider_primitives.sender *)
      let soma_native_6b65726e656c5f7472616e73706f72745f70726f76696465725f7072696d697469766573_73656e646572 : (unit) -> (Soma_algebraic_87999d82b553a903a47cc06ad08bbea7c3f58491a24443649ec6469e50dbbc1c.t -> Soma_callable_714300227b73df841acd54593a92b7d0bc50d49aa5d182909fc93a9612163145.t) =
        fun a0 -> (fun (record : Soma_algebraic_87999d82b553a903a47cc06ad08bbea7c3f58491a24443649ec6469e50dbbc1c.t) -> record.Soma_algebraic_87999d82b553a903a47cc06ad08bbea7c3f58491a24443649ec6469e50dbbc1c.udp_send)

      (* native kernel_transport_provider_primitives.set_eof *)
      let soma_native_6b65726e656c5f7472616e73706f72745f70726f76696465725f7072696d697469766573_7365745f656f66 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> bool -> unit) =
        fun a0 -> (fun (record : Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) value -> record.Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.eof <- value)

      (* native kernel_transport_provider_primitives.receive_callback *)
      let soma_native_6b65726e656c5f7472616e73706f72745f70726f76696465725f7072696d697469766573_726563656976655f63616c6c6261636b : (unit) -> ((string, (Uint63.t, (string, unit) Soma_effect.callback) Soma_effect.callback) Soma_effect.callback -> string -> Uint63.t -> string -> unit) =
        fun a0 -> Fun.id

      (* native kernel_transport_provider_primitives.set_error *)
      let soma_native_6b65726e656c5f7472616e73706f72745f70726f76696465725f7072696d697469766573_7365745f6572726f72 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> Uint63.t -> unit) =
        fun a0 -> (fun (record : Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) value -> record.Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.serr <- value)

      (* native kernel_transport_provider_primitives.set_field *)
      let soma_native_6b65726e656c5f7472616e73706f72745f70726f76696465725f7072696d697469766573_7365745f6669656c64 : (unit) -> ((Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> Uint63.t -> unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> Uint63.t -> unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> Uint63.t -> unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> bool -> unit) -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> Kernel_transport.transport_field -> Uint63.t -> unit) =
        fun a0 -> Kernel_transport.set_field

      (* native kernel_transport_provider_primitives.set_port *)
      let soma_native_6b65726e656c5f7472616e73706f72745f70726f76696465725f7072696d697469766573_7365745f706f7274 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> Uint63.t -> unit) =
        fun a0 -> (fun (record : Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) value -> record.Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.lport <- value)

      (* native kernel_transport_provider_primitives.allowed *)
      let soma_native_6b65726e656c5f7472616e73706f72745f70726f76696465725f7072696d697469766573_616c6c6f776564 : (unit) -> ((string -> Uint63.t -> bool) Soma_handles.reference) =
        fun a0 -> Net.allowed

      (* native kernel_transport_provider_primitives.send_function *)
      let soma_native_6b65726e656c5f7472616e73706f72745f70726f76696465725f7072696d697469766573_73656e645f66756e6374696f6e : (unit) -> ((Uint63.t, (string, (Uint63.t, (string, unit) Soma_effect.callback) Soma_effect.callback) Soma_effect.callback) Soma_effect.callback -> Uint63.t -> string -> Uint63.t -> string -> unit) =
        fun a0 -> Fun.id

      (* native kernel_transport_provider_primitives.packets_of *)
      let soma_native_6b65726e656c5f7472616e73706f72745f70726f76696465725f7072696d697469766573_7061636b6574735f6f66 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> ((string * Uint63.t * string)) Queue.t) =
        fun a0 -> (fun (record : Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) -> record.Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.udpq)

      (* native kernel_transport_provider_primitives.listen_function *)
      let soma_native_6b65726e656c5f7472616e73706f72745f70726f76696465725f7072696d697469766573_6c697374656e5f66756e6374696f6e : (unit) -> ((Uint63.t, unit) Soma_effect.callback -> Uint63.t -> unit) =
        fun a0 -> Fun.id

      (* native kernel_transport_provider_primitives.on_packet *)
      let soma_native_6b65726e656c5f7472616e73706f72745f70726f76696465725f7072696d697469766573_6f6e5f7061636b6574 : (unit) -> (Uint63.t -> string -> Uint63.t -> string -> (unit) Kernel_transport.transport_action) =
        fun a0 -> Kernel_transport.received

      (* native kernel_proc_layout_native.read_process_state *)
      let soma_native_6b65726e656c5f70726f635f6c61796f75745f6e6174697665_726561645f70726f636573735f7374617465 : (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> a0.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.process_state

      (* native kernel_proc_layout_native.read_owned_span *)
      let soma_native_6b65726e656c5f70726f635f6c61796f75745f6e6174697665_726561645f6f776e65645f7370616e : (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) -> (((Uint63.t * Uint63.t) * Uint63.t) option) =
        fun a0 -> a0.Kernel_process.proc_owned_space

      (* native kernel_objects_native.null_object *)
      let soma_native_6b65726e656c5f6f626a656374735f6e6174697665_6e756c6c5f6f626a656374 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind) =
        fun a0 -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Null

      (* native kernel_object_provider_primitives.semaphore *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_73656d6170686f7265 : (unit) -> ((Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind -> bool option) -> (unit -> bool) -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind -> bool) =
        fun a0 -> Kernel_object_io.unwrap_owned

      (* native kernel_object_provider_primitives.pipe_word *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_706970655f776f7264 : (unit) -> ((Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe -> Uint63.t) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe -> Uint63.t) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe -> Uint63.t) -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe -> Kernel_object_io.pipe_field -> Uint63.t) =
        fun a0 -> Kernel_object_io.get_pipe_word

      (* native kernel_object_provider_primitives.buffer_length *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_6275666665725f6c656e677468 : (unit) -> (Soma_effect.text_buffer -> Uint63.t) =
        fun a0 -> Buffer.length

      (* native kernel_object_provider_primitives.socket_flow *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_736f636b65745f666c6f77 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> Net.flow option) =
        fun a0 -> (fun (record : Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) -> record.Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.flow)

      (* native kernel_object_provider_primitives.socket_peer *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_736f636b65745f70656572 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> (string * Uint63.t) option) =
        fun a0 -> (fun (record : Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) -> record.Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.peer)

      (* native kernel_object_provider_primitives.socket_type *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_736f636b65745f74797065 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> Uint63.t) =
        fun a0 -> (fun (record : Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) -> record.Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.stype)

      (* native kernel_object_provider_primitives.pipe_generation *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_706970655f67656e65726174696f6e : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe -> Uint63.t) =
        fun a0 -> (fun (record : Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe) -> record.Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pgen)

      (* native kernel_object_provider_primitives.queue_empty *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_71756575655f656d707479 : (unit) -> (((string * Uint63.t * string)) Queue.t -> bool) =
        fun a0 -> Queue.is_empty

      (* native kernel_object_provider_primitives.borrow *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_626f72726f77 : 'a 'b. (unit) -> (('a, 'b) Soma_effect.callback -> 'a -> 'b) =
        fun a0 -> Fun.id

      (* native kernel_object_provider_primitives.readers *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_72656164657273 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe -> Uint63.t) =
        fun a0 -> (fun (record : Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe) -> record.Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.readers)

      (* native kernel_object_provider_primitives.text_length *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_746578745f6c656e677468 : (unit) -> (string -> Uint63.t) =
        fun a0 -> String.length

      (* native kernel_object_provider_primitives.random *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_72616e646f6d : (unit) -> (unit -> (Tty.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) Kernel_object_io.kind_view) =
        fun a0 -> Kernel_object_io.view_random

      (* native kernel_object_provider_primitives.reader *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_726561646572 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe -> (Tty.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) Kernel_object_io.kind_view) =
        fun a0 -> Kernel_object_io.view_reader

      (* native kernel_object_provider_primitives.socket *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_736f636b6574 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> (Tty.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) Kernel_object_io.kind_view) =
        fun a0 -> Kernel_object_io.view_socket

      (* native kernel_object_provider_primitives.writer *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_777269746572 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe -> (Tty.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) Kernel_object_io.kind_view) =
        fun a0 -> Kernel_object_io.view_writer

      (* native kernel_object_provider_primitives.timer_next *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_74696d65725f6e657874 : (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind) -> (Uint63.t option) =
        fun a0 -> match a0 with Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Timer { next = payload; _ } -> Some payload | _ -> None

      (* native kernel_object_provider_primitives.pipe_buffer *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_706970655f627566666572 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe -> Soma_effect.text_buffer) =
        fun a0 -> (fun (record : Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe) -> record.Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pbuf)

      (* native kernel_object_provider_primitives.event_semaphore *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_6576656e745f73656d6170686f7265 : (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind) -> (bool option) =
        fun a0 -> match a0 with Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Event { sema = payload; _ } -> Some payload | _ -> None

      (* native kernel_object_provider_primitives.directory *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_6469726563746f7279 : (unit) -> (unit -> (Tty.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) Kernel_object_io.kind_view) =
        fun a0 -> Kernel_object_io.view_directory

      (* native kernel_object_provider_primitives.classify *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_636c617373696679 : (unit) -> ((unit -> (Tty.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) Kernel_object_io.kind_view) -> (unit -> (Tty.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) Kernel_object_io.kind_view) -> (Tty.t -> (Tty.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) Kernel_object_io.kind_view) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe -> (Tty.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) Kernel_object_io.kind_view) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe -> (Tty.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) Kernel_object_io.kind_view) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe -> (Tty.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) Kernel_object_io.kind_view) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind -> (Tty.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) Kernel_object_io.kind_view) -> (unit -> (Tty.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) Kernel_object_io.kind_view) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind -> (Tty.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) Kernel_object_io.kind_view) -> (unit -> (Tty.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) Kernel_object_io.kind_view) -> (unit -> (Tty.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) Kernel_object_io.kind_view) -> (unit -> (Tty.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) Kernel_object_io.kind_view) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> (Tty.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) Kernel_object_io.kind_view) -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind -> (Tty.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) Kernel_object_io.kind_view) =
        fun a0 -> (fun handler0 handler1 handler2 handler3 handler4 handler5 handler6 handler7 handler8 handler9 handler10 handler11 handler12 value -> match value with | Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Reg _ -> handler0 () | Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Dirh _ -> handler1 () | Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Tty payload0 -> handler2 payload0 | Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.PipeR payload0 -> handler3 payload0 | Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.PipeW payload0 -> handler4 payload0 | Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Sockpair { rx = payload0; tx = payload1; _ } -> handler5 payload0 payload1 | Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Event _ -> handler6 value | Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Epoll _ -> handler7 () | Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Timer _ -> handler8 value | Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Null -> handler9 () | Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Zero -> handler10 () | Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Rand -> handler11 () | Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Sock payload0 -> handler12 payload0)

      (* native kernel_object_provider_primitives.writers *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_77726974657273 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe -> Uint63.t) =
        fun a0 -> (fun (record : Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe) -> record.Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.writers)

      (* native kernel_object_provider_primitives.write_plan *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_77726974655f706c616e : (unit) -> ((string -> Uint63.t) -> Kernel_object_io.observed_source -> bool -> bool -> string -> Kernel_io.io_action) =
        fun a0 -> Kernel_object_io.native_write_plan

      (* native kernel_object_provider_primitives.event_count *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_6576656e745f636f756e74 : (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind) -> (Uint63.t option) =
        fun a0 -> match a0 with Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Event { cnt = payload; _ } -> Some payload | _ -> None

      (* native kernel_object_provider_primitives.socket_eof *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_736f636b65745f656f66 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> bool) =
        fun a0 -> (fun (record : Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) -> record.Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.eof)

      (* native kernel_object_provider_primitives.transport_plan *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_7472616e73706f72745f706c616e : (unit) -> (Uint63.t -> Uint63.t -> bool -> bool -> bool -> bool -> (string * Uint63.t) option -> (string * Uint63.t) option -> string -> Uint63.t -> (Uint63.t) Kernel_transport.transport_action) =
        fun a0 -> Kernel_transport.send_plan

      (* native kernel_object_provider_primitives.socket_connecting *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_736f636b65745f636f6e6e656374696e67 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> bool) =
        fun a0 -> (fun (record : Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) -> record.Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.connecting)

      (* native kernel_object_provider_primitives.timer_ticks *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_74696d65725f7469636b73 : (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind) -> (Uint63.t option) =
        fun a0 -> match a0 with Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Timer { ticks = payload; _ } -> Some payload | _ -> None

      (* native kernel_object_provider_primitives.terminal_readable *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_7465726d696e616c5f7265616461626c65 : (unit) -> (Tty.t -> bool) =
        fun a0 -> Tty.readable

      (* native kernel_object_provider_primitives.read_plan *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_726561645f706c616e : (unit) -> ((string -> Uint63.t) -> Kernel_object_io.observed_source -> bool -> Uint63.t -> Uint63.t -> Kernel_io.io_action) =
        fun a0 -> Kernel_object_io.native_read_plan

      (* native kernel_object_provider_primitives.timer_interval *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_74696d65725f696e74657276616c : (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind) -> (Uint63.t option) =
        fun a0 -> match a0 with Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Timer { interval = payload; _ } -> Some payload | _ -> None

      (* native kernel_object_provider_primitives.socket_buffer *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_736f636b65745f627566666572 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> Soma_effect.text_buffer) =
        fun a0 -> (fun (record : Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) -> record.Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.rx)

      (* native kernel_object_provider_primitives.get_socket_flag *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_6765745f736f636b65745f666c6167 : (unit) -> ((Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> bool) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> bool) -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> Kernel_object_io.socket_bool -> bool) =
        fun a0 -> Kernel_object_io.get_socket_flag

      (* native kernel_object_provider_primitives.get_socket_word *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_6765745f736f636b65745f776f7264 : (unit) -> ((Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> Uint63.t) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> Uint63.t) -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> Kernel_object_io.socket_field -> Uint63.t) =
        fun a0 -> Kernel_object_io.get_socket_word

      (* native kernel_object_provider_primitives.socket_error *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_736f636b65745f6572726f72 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> Uint63.t) =
        fun a0 -> (fun (record : Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) -> record.Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.serr)

      (* native kernel_object_provider_primitives.socket_queue *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_736f636b65745f7175657565 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> ((string * Uint63.t * string)) Queue.t) =
        fun a0 -> (fun (record : Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) -> record.Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.udpq)

      (* native kernel_object_provider_primitives.read_stack *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_726561645f737461636b : (unit) -> (Net.t option Soma_handles.reference -> Net.t option) =
        fun a0 -> Stdlib.( ! )

      (* native kernel_object_provider_primitives.kind_word *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_6b696e645f776f7264 : (unit) -> ((Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind -> Uint63.t option) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind -> Uint63.t option) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind -> Uint63.t option) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind -> Uint63.t option) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind -> Uint63.t option) -> (unit -> Uint63.t) -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind -> Kernel_object_io.kind_field -> Uint63.t) =
        fun a0 -> Kernel_object_io.get_kind_word

      (* native kernel_object_provider_primitives.event_generation *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_6576656e745f67656e65726174696f6e : (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind) -> (Uint63.t option) =
        fun a0 -> match a0 with Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Event { egen = payload; _ } -> Some payload | _ -> None

      (* native kernel_object_provider_primitives.object_kind *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_6f626a6563745f6b696e64 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind) =
        fun a0 -> (fun (record : Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj) -> record.Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.k)

      (* native kernel_object_provider_primitives.tty *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_747479 : (unit) -> (Tty.t -> (Tty.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) Kernel_object_io.kind_view) =
        fun a0 -> Kernel_object_io.view_terminal

      (* native kernel_object_provider_primitives.file *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_66696c65 : (unit) -> (unit -> (Tty.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) Kernel_object_io.kind_view) =
        fun a0 -> Kernel_object_io.view_file

      (* native kernel_object_provider_primitives.null *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_6e756c6c : (unit) -> (unit -> (Tty.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) Kernel_object_io.kind_view) =
        fun a0 -> Kernel_object_io.view_null

      (* native kernel_object_provider_primitives.pair *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_70616972 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe -> (Tty.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) Kernel_object_io.kind_view) =
        fun a0 -> Kernel_object_io.view_pair

      (* native kernel_object_provider_primitives.zero *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_7a65726f : (unit) -> (unit -> (Tty.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) Kernel_object_io.kind_view) =
        fun a0 -> Kernel_object_io.view_zero

      (* native kernel_object_provider_primitives.build *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_6275696c64 : (unit) -> ((Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj -> (Tty.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) Kernel_object_io.kind_view) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj -> Uint63.t) -> (Tty.t -> bool) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe -> Soma_effect.text_buffer) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe -> Kernel_object_io.pipe_field -> Uint63.t) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind -> Kernel_object_io.kind_field -> Uint63.t) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind -> bool) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> Kernel_object_io.socket_field -> Uint63.t) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> Kernel_object_io.socket_bool -> bool) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> Net.flow option) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> Soma_effect.text_buffer) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> bool) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> (string * Uint63.t) option) -> (unit -> Net.t option) -> (Soma_effect.text_buffer -> Uint63.t) -> (string -> Uint63.t) -> (Kernel_object_io.observed_source -> bool) -> (Kernel_object_io.observed_source -> bool -> Uint63.t -> Uint63.t -> Kernel_io.io_action) -> (Kernel_object_io.observed_source -> bool -> bool -> string -> Kernel_io.io_action) -> (Uint63.t -> Uint63.t -> bool -> bool -> bool -> bool -> (string * Uint63.t) option -> (string * Uint63.t) option -> string -> Uint63.t -> (Uint63.t) Kernel_transport.transport_action) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Tty.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, Soma_effect.text_buffer, Net.flow, Net.t, Kernel_io.io_action, (Uint63.t) Kernel_transport.transport_action) Kernel_object_io.intrinsics) =
        fun a0 -> Kernel_object_io.make_intrinsics

      (* native kernel_object_provider_primitives.event *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_6576656e74 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind -> (Tty.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) Kernel_object_io.kind_view) =
        fun a0 -> Kernel_object_io.view_event

      (* native kernel_object_provider_primitives.flags *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_666c616773 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj -> Uint63.t) =
        fun a0 -> (fun (record : Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj) -> record.Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.fl)

      (* native kernel_object_provider_primitives.other *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_6f74686572 : (unit) -> (unit -> (Tty.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) Kernel_object_io.kind_view) =
        fun a0 -> Kernel_object_io.view_other

      (* native kernel_object_provider_primitives.ready *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_7265616479 : (unit) -> (Kernel_object_io.observed_source -> bool) =
        fun a0 -> Kernel_object_io.native_ready_source

      (* native kernel_object_provider_primitives.timer *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_74696d6572 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind -> (Tty.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) Kernel_object_io.kind_view) =
        fun a0 -> Kernel_object_io.view_timer

      (* native kernel_object_provider_primitives.stack_ref *)
      let soma_native_6b65726e656c5f6f626a6563745f70726f76696465725f7072696d697469766573_737461636b5f726566 : (unit) -> (Net.t option Soma_handles.reference) =
        fun a0 -> Net.stack

      (* native kernel_object_io_primitives.make_pipe_write *)
      let soma_native_6b65726e656c5f6f626a6563745f696f5f7072696d697469766573_6d616b655f706970655f7772697465 : ((Uint63.t) * ((Uint63.t) * (Uint63.t))) -> (Kernel_io.io_source) =
        fun (a0, (a1, a2)) -> Kernel_io.Io_pipe_write (a0, a1, a2)

      (* native kernel_object_io_primitives.make_bad *)
      let soma_native_6b65726e656c5f6f626a6563745f696f5f7072696d697469766573_6d616b655f626164 : (unit) -> (Kernel_io.io_source) =
        fun a0 -> Kernel_io.Io_bad

      (* native kernel_object_io_primitives.make_tty *)
      let soma_native_6b65726e656c5f6f626a6563745f696f5f7072696d697469766573_6d616b655f747479 : (bool) -> (Kernel_io.io_source) =
        fun a0 -> Kernel_io.Io_tty a0

      (* native kernel_object_io_primitives.raw_ready *)
      let soma_native_6b65726e656c5f6f626a6563745f696f5f7072696d697469766573_7261775f7265616479 : (Kernel_io.io_source) -> (bool) =
        fun a0 -> Kernel_io.wait_ready a0

      (* native kernel_object_io_primitives.raw_write *)
      let soma_native_6b65726e656c5f6f626a6563745f696f5f7072696d697469766573_7261775f7772697465 : ((string -> Uint63.t) * ((Kernel_io.io_source) * ((bool) * ((bool) * (string))))) -> (Kernel_io.io_action) =
        fun (a0, (a1, (a2, (a3, a4)))) -> Kernel_io.write_object a0 a1 a2 a3 a4

      (* native kernel_object_io_primitives.make_event *)
      let soma_native_6b65726e656c5f6f626a6563745f696f5f7072696d697469766573_6d616b655f6576656e74 : ((Uint63.t) * ((bool) * (Uint63.t))) -> (Kernel_io.io_source) =
        fun (a0, (a1, a2)) -> Kernel_io.Io_event (a0, a1, a2)

      (* native kernel_object_io_primitives.make_timer *)
      let soma_native_6b65726e656c5f6f626a6563745f696f5f7072696d697469766573_6d616b655f74696d6572 : ((Uint63.t) * ((Uint63.t) * (Uint63.t))) -> (Kernel_io.io_source) =
        fun (a0, (a1, a2)) -> Kernel_io.Io_timer (a0, a1, a2)

      (* native kernel_object_io_primitives.raw_read *)
      let soma_native_6b65726e656c5f6f626a6563745f696f5f7072696d697469766573_7261775f72656164 : ((string -> Uint63.t) * ((Kernel_io.io_source) * ((bool) * ((Uint63.t) * (Uint63.t))))) -> (Kernel_io.io_action) =
        fun (a0, (a1, (a2, (a3, a4)))) -> Kernel_io.read_object a0 a1 a2 a3 a4

      (* native kernel_object_io_primitives.create_io *)
      let soma_native_6b65726e656c5f6f626a6563745f696f5f7072696d697469766573_6372656174655f696f : 'thread 'receiver 'io. ((('thread, 'receiver, 'io) Soma_callable_1d8acb79347ce2f88a1de8ee01a3a9f9573686beb9edeb8c9c2ff2d13137cbd9.t) * (('thread) * (('receiver) * ((bool) * (((string, Uint63.t Soma_handles.promise) Soma_effect.callback) * ((unit, Uint63.t Soma_handles.promise) Soma_effect.callback)))))) -> ('io) =
        fun (a0, (a1, (a2, (a3, (a4, a5))))) -> a0 a1 a2 ~write:a3 ~send:a4 ~retry:a5

      (* native kernel_object_io_primitives.make_datagram *)
      let soma_native_6b65726e656c5f6f626a6563745f696f5f7072696d697469766573_6d616b655f646174616772616d : (bool) -> (Kernel_io.io_source) =
        fun a0 -> Kernel_io.Io_datagram a0

      (* native kernel_object_io_primitives.make_pipe_read *)
      let soma_native_6b65726e656c5f6f626a6563745f696f5f7072696d697469766573_6d616b655f706970655f72656164 : ((Uint63.t) * (Uint63.t)) -> (Kernel_io.io_source) =
        fun (a0, a1) -> Kernel_io.Io_pipe_read (a0, a1)

      (* native kernel_object_io_primitives.make_file *)
      let soma_native_6b65726e656c5f6f626a6563745f696f5f7072696d697469766573_6d616b655f66696c65 : (unit) -> (Kernel_io.io_source) =
        fun a0 -> Kernel_io.Io_file

      (* native kernel_object_io_primitives.make_null *)
      let soma_native_6b65726e656c5f6f626a6563745f696f5f7072696d697469766573_6d616b655f6e756c6c : (unit) -> (Kernel_io.io_source) =
        fun a0 -> Kernel_io.Io_null

      (* native kernel_object_io_primitives.make_zero *)
      let soma_native_6b65726e656c5f6f626a6563745f696f5f7072696d697469766573_6d616b655f7a65726f : (unit) -> (Kernel_io.io_source) =
        fun a0 -> Kernel_io.Io_zero

      (* native kernel_object_io_primitives.wait_case *)
      let soma_native_6b65726e656c5f6f626a6563745f696f5f7072696d697469766573_776169745f63617365 : (Soma_variant_eca9039a93dd3de32f4aca7804e52dda7ba623d0f266a14f893cc502d5fb18df.t) -> ((unit, (unit, (unit, unit) result) result) result) =
        fun a0 -> match a0 with | `Ok payload -> Stdlib.Ok (payload) | `Timeout -> Stdlib.Error (Stdlib.Ok (())) | `Dead -> Stdlib.Error (Stdlib.Error (Stdlib.Ok (()))) | `Intr -> Stdlib.Error (Stdlib.Error (Stdlib.Error (())))

      (* native kernel_object_io_primitives.make_directory *)
      let soma_native_6b65726e656c5f6f626a6563745f696f5f7072696d697469766573_6d616b655f6469726563746f7279 : (unit) -> (Kernel_io.io_source) =
        fun a0 -> Kernel_io.Io_directory

      (* native kernel_object_io_primitives.make_random *)
      let soma_native_6b65726e656c5f6f626a6563745f696f5f7072696d697469766573_6d616b655f72616e646f6d : (unit) -> (Kernel_io.io_source) =
        fun a0 -> Kernel_io.Io_random

      (* native kernel_object_io_primitives.make_stream *)
      let soma_native_6b65726e656c5f6f626a6563745f696f5f7072696d697469766573_6d616b655f73747265616d : ((Uint63.t) * ((Uint63.t) * ((bool) * ((bool) * (bool))))) -> (Kernel_io.io_source) =
        fun (a0, (a1, (a2, (a3, a4)))) -> Kernel_io.Io_stream (a0, a1, a2, a3, a4)

      (* native kernel_io_root_primitives.invoke_wait *)
      let soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_696e766f6b655f77616974 : (unit) -> (Soma_callable_4263fedd7d5bc41aa9696f9dd06548df1216827bfcf7d2b9a067611595c22b96.t -> Uint63.t option -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> (unit -> unit option) -> (unit) Soma_variant_a4e5c39cb42f85e6915d4e2a9f191f129b212ac95e0053576e330d547a5d6ca5.t Soma_handles.promise) =
        fun a0 -> fun receiver value0 value1 value2 -> receiver ?deadline:value0 value1 value2

      (* native kernel_io_root_primitives.zero_value *)
      let soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_7a65726f5f76616c7565 : (unit) -> (Uint63.t -> Uint63.t -> Uint63.t -> unit) =
        fun a0 -> Guest.memset

      (* native kernel_io_root_primitives.source_entry *)
      let soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_736f757263655f656e747279 : (unit) -> (Kernel_object_io.observed_source -> Kernel_io.io_source) =
        fun a0 -> Object_io_runtime.canonical_source

      (* native kernel_io_root_primitives.effects_entry *)
      let soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_656666656374735f656e747279 : (unit) -> ((Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Tty.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, Soma_effect.text_buffer, Net.flow, Net.t, Kernel_io.io_action, (Uint63.t) Kernel_transport.transport_action) Kernel_object_io.intrinsics -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Kernel_io.effects) Soma_callable_1d8acb79347ce2f88a1de8ee01a3a9f9573686beb9edeb8c9c2ff2d13137cbd9.t -> (Kernel_io.effects -> Kernel_io.io_action -> Uint63.t Soma_handles.promise) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> Soma_algebraic_87999d82b553a903a47cc06ad08bbea7c3f58491a24443649ec6469e50dbbc1c.t option -> Kernel_transport.effects) -> (Kernel_transport.effects -> (Uint63.t) Kernel_transport.transport_action -> Uint63.t) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Tty.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, Soma_effect.text_buffer, Soma_algebraic_87999d82b553a903a47cc06ad08bbea7c3f58491a24443649ec6469e50dbbc1c.flow, Soma_algebraic_87999d82b553a903a47cc06ad08bbea7c3f58491a24443649ec6469e50dbbc1c.t, Kernel_io.io_action, (Uint63.t) Kernel_transport.transport_action, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Kernel_io.effects, Kernel_transport.effects) Kernel_object_io.effects) =
        fun a0 -> Object_io_runtime.make_effects

      (* native kernel_io_root_primitives.invalid_async_factory *)
      let soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_696e76616c69645f6173796e635f666163746f7279 : (unit) -> (unit -> unit -> Uint63.t Soma_handles.promise) =
        fun a0 -> (fun () -> fun () -> Stdlib.raise (Stdlib.Assert_failure (__FILE__, 139, 15)))

      (* native kernel_io_root_primitives.perform_entry *)
      let soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_706572666f726d5f656e747279 : (unit) -> (Kernel_io.memory -> Kernel_io.effects -> Kernel_io.io_action -> Uint63.t Soma_handles.promise) =
        fun a0 -> Io_runtime.perform

      (* native kernel_io_root_primitives.shared_value *)
      let soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_7368617265645f76616c7565 : (unit) -> ((Uint63.t, (Uint63.t * Uint63.t * Uint63.t) list) Soma_effect.table) =
        fun a0 -> shared_maps

      (* native kernel_io_root_primitives.transport_perform *)
      let soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_7472616e73706f72745f706572666f726d : (unit) -> (Kernel_transport.effects -> (Uint63.t) Kernel_transport.transport_action -> Uint63.t) =
        fun a0 -> Transport_runtime.perform

      (* native kernel_io_root_primitives.read_entry *)
      let soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_726561645f656e747279 : (unit) -> ((Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Tty.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, Soma_effect.text_buffer, Soma_algebraic_87999d82b553a903a47cc06ad08bbea7c3f58491a24443649ec6469e50dbbc1c.flow, Soma_algebraic_87999d82b553a903a47cc06ad08bbea7c3f58491a24443649ec6469e50dbbc1c.t, Kernel_io.io_action, (Uint63.t) Kernel_transport.transport_action, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Kernel_io.effects, Kernel_transport.effects) Kernel_object_io.effects -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj -> Uint63.t -> Uint63.t -> Uint63.t Soma_handles.promise) =
        fun a0 -> Object_io_runtime.read

      (* native kernel_io_root_primitives.invalid_bool_factory *)
      let soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_696e76616c69645f626f6f6c5f666163746f7279 : (unit) -> (unit -> unit -> bool) =
        fun a0 -> (fun () -> fun () -> Stdlib.raise (Stdlib.Assert_failure (__FILE__, 139, 65)))

      (* native kernel_io_root_primitives.clock_value *)
      let soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_636c6f636b5f76616c7565 : (unit) -> (unit -> Uint63.t) =
        fun a0 -> mono_ns

      (* native kernel_io_root_primitives.random_value *)
      let soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_72616e646f6d5f76616c7565 : (unit) -> (Uint63.t -> string) =
        fun a0 -> Mirage_crypto_rng.generate

      (* native kernel_io_root_primitives.object_entry *)
      let soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_6f626a6563745f656e747279 : (unit) -> ((unit -> Uint63.t) -> (unit -> bool) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Tty.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, Soma_effect.text_buffer, Net.flow, Net.t, Kernel_io.io_action, (Uint63.t) Kernel_transport.transport_action) Kernel_object_io.intrinsics) =
        fun a0 -> Kernel_object_provider.make

      (* native kernel_io_root_primitives.on_wait_value *)
      let soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_6f6e5f776169745f76616c7565 : (unit) -> ((unit) Soma_variant_a4e5c39cb42f85e6915d4e2a9f191f129b212ac95e0053576e330d547a5d6ca5.t -> bool) =
        fun a0 -> Object_io_runtime.native_wait_result

      (* native kernel_io_root_primitives.write_entry *)
      let soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_77726974655f656e747279 : (unit) -> ((Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Tty.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, Soma_effect.text_buffer, Soma_algebraic_87999d82b553a903a47cc06ad08bbea7c3f58491a24443649ec6469e50dbbc1c.flow, Soma_algebraic_87999d82b553a903a47cc06ad08bbea7c3f58491a24443649ec6469e50dbbc1c.t, Kernel_io.io_action, (Uint63.t) Kernel_transport.transport_action, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Kernel_io.effects, Kernel_transport.effects) Kernel_object_io.effects -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj -> string -> Uint63.t Soma_handles.promise) =
        fun a0 -> Object_io_runtime.write

      (* native kernel_io_root_primitives.invalid_word_factory *)
      let soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_696e76616c69645f776f72645f666163746f7279 : (unit) -> (unit -> unit -> Uint63.t) =
        fun a0 -> (fun () -> fun () -> Stdlib.raise (Stdlib.Assert_failure (__FILE__, 139, 40)))

      (* native kernel_io_root_primitives.invalid_packet_factory *)
      let soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_696e76616c69645f7061636b65745f666163746f7279 : (unit) -> (unit -> unit -> string option) =
        fun a0 -> (fun () -> fun () -> Stdlib.raise (Stdlib.Assert_failure (__FILE__, 140, 65)))

      (* native kernel_io_root_primitives.buffer_entry *)
      let soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_6275666665725f656e747279 : (unit) -> ((Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Tty.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, Soma_effect.text_buffer, Net.flow, Net.t, Kernel_io.io_action, (Uint63.t) Kernel_transport.transport_action) Kernel_object_io.intrinsics -> bool -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj -> Soma_effect.text_buffer) =
        fun a0 -> Object_io_runtime.native_buffer

      (* native kernel_io_root_primitives.notify_value *)
      let soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_6e6f746966795f76616c7565 : (unit) -> (unit -> unit) =
        fun a0 -> notify

      (* native kernel_io_root_primitives.queue_entry *)
      let soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_71756575655f656e747279 : (unit) -> (Kernel_flow_runtime.operators -> (unit -> unit) -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> string -> (bool, unit) Soma_effect.callback -> unit) =
        fun a0 -> Kernel_flow_provider.queue_write

      (* native kernel_io_root_primitives.send_entry *)
      let soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_73656e645f656e747279 : (unit) -> ((Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Tty.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, Soma_effect.text_buffer, Soma_algebraic_87999d82b553a903a47cc06ad08bbea7c3f58491a24443649ec6469e50dbbc1c.flow, Soma_algebraic_87999d82b553a903a47cc06ad08bbea7c3f58491a24443649ec6469e50dbbc1c.t, Kernel_io.io_action, (Uint63.t) Kernel_transport.transport_action, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Kernel_io.effects, Kernel_transport.effects) Kernel_object_io.effects -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj -> string -> (string * Uint63.t) option -> Uint63.t Soma_handles.promise) =
        fun a0 -> Object_io_runtime.send

      (* native kernel_io_root_primitives.ready_entry *)
      let soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_72656164795f656e747279 : (unit) -> ((Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Tty.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, Soma_effect.text_buffer, Net.flow, Net.t, Kernel_io.io_action, (Uint63.t) Kernel_transport.transport_action) Kernel_object_io.intrinsics -> bool -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj -> unit option) =
        fun a0 -> Object_io_runtime.native_ready

      (* native kernel_io_root_primitives.member *)
      let soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_6d656d626572 : (unit) -> ((Uint63.t, (Uint63.t * Uint63.t * Uint63.t) list) Soma_effect.table -> Uint63.t -> bool) =
        fun a0 -> Hashtbl.mem

      (* native kernel_io_root_primitives.object_bool_factory *)
      let soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_6f626a6563745f626f6f6c5f666163746f7279 : (unit) -> (unit -> unit -> bool) =
        fun a0 -> (fun () -> fun () -> Stdlib.raise (Stdlib.Assert_failure (__FILE__, 129, 66)))

      (* native kernel_io_root_primitives.transport_entry *)
      let soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_7472616e73706f72745f656e747279 : (unit) -> ((Uint63.t -> string) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> string -> (bool, unit) Soma_effect.callback -> unit) -> (unit -> unit) -> (unit -> unit) -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> Soma_algebraic_87999d82b553a903a47cc06ad08bbea7c3f58491a24443649ec6469e50dbbc1c.t option -> Kernel_transport.effects) =
        fun a0 -> Kernel_transport_provider.make

      (* native kernel_io_root_primitives.label_source *)
      let soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_6c6162656c5f736f75726365 : (bool -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj -> Kernel_io.io_source) -> (Soma_callable_a5873fda5e0bbbcbd357ec946f2ca7917431f346893d48952dd16ff28f50b4e3.t) =
        fun a0 -> (fun ~write:value0 value1 -> a0 value0 value1)

      (* native kernel_io_root_primitives.store_value *)
      let soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_73746f72655f76616c7565 : (unit) -> (Uint63.t -> Uint63.t -> unit) =
        fun a0 -> Guest.set_u64

      (* native kernel_io_root_primitives.poke_value *)
      let soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_706f6b655f76616c7565 : (unit) -> (Uint63.t -> string -> unit) =
        fun a0 -> Guest.poke

      (* native kernel_io_root_primitives.label_io *)
      let soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_6c6162656c5f696f : (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj -> bool -> (string, Uint63.t Soma_handles.promise) Soma_effect.callback -> (unit, Uint63.t Soma_handles.promise) Soma_effect.callback -> Kernel_io.effects) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Kernel_io.effects) Soma_callable_1d8acb79347ce2f88a1de8ee01a3a9f9573686beb9edeb8c9c2ff2d13137cbd9.t) =
        fun a0 -> (fun value0 value1 ~write:value2 ~send:value3 ~retry:value4 -> a0 value0 value1 value2 value3 value4)

      (* native kernel_io_root_primitives.memory_entry *)
      let soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_6d656d6f72795f656e747279 : (unit) -> ((Uint63.t -> Uint63.t -> Uint63.t -> unit) -> (Uint63.t -> string -> unit) -> (Uint63.t -> Uint63.t -> unit) -> Kernel_io.memory) =
        fun a0 -> Io_runtime.make_memory

      (* native kernel_io_root_primitives.invalid_unit_factory *)
      let soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_696e76616c69645f756e69745f666163746f7279 : (unit) -> (unit -> unit -> unit) =
        fun a0 -> (fun () -> fun () -> Stdlib.raise (Stdlib.Assert_failure (__FILE__, 140, 15)))

      (* native kernel_io_root_primitives.object_word_factory *)
      let soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_6f626a6563745f776f72645f666163746f7279 : (unit) -> (unit -> unit -> Uint63.t) =
        fun a0 -> (fun () -> fun () -> Stdlib.raise (Stdlib.Assert_failure (__FILE__, 129, 41)))

      (* native kernel_io_root_primitives.queue_invalid_factory *)
      let soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_71756575655f696e76616c69645f666163746f7279 : (unit) -> (unit -> unit -> unit) =
        fun a0 -> (fun () -> fun () -> Stdlib.raise (Stdlib.Assert_failure (__FILE__, 143, 83)))

      (* native kernel_io_root_primitives.io_entry *)
      let soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_696f5f656e747279 : (unit) -> ((Uint63.t -> bool) -> (Uint63.t -> Uint63.t -> string -> unit) -> (Uint63.t -> string) -> (unit -> Soma_effect.text_buffer) -> (Uint63.t -> (unit -> unit option) -> (unit) Soma_variant_a4e5c39cb42f85e6915d4e2a9f191f129b212ac95e0053576e330d547a5d6ca5.t Soma_handles.promise) -> (unit -> unit option) -> ((unit) Soma_variant_a4e5c39cb42f85e6915d4e2a9f191f129b212ac95e0053576e330d547a5d6ca5.t -> bool) -> (unit -> Uint63.t) -> (unit -> unit) -> (unit -> Uint63.t Soma_handles.promise) -> (unit -> Uint63.t) -> (unit -> bool) -> (unit -> unit) -> (unit -> string) -> (unit -> string option) -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj -> (string, Uint63.t Soma_handles.promise) Soma_effect.callback -> (unit, Uint63.t Soma_handles.promise) Soma_effect.callback -> Kernel_io.effects) =
        fun a0 -> Kernel_io_effect_provider.make

      (* native kernel_io_root_primitives.transport_invalid_factory *)
      let soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_7472616e73706f72745f696e76616c69645f666163746f7279 : (unit) -> (unit -> unit -> unit) =
        fun a0 -> (fun () -> fun () -> Stdlib.raise (Stdlib.Assert_failure (__FILE__, 147, 15)))

      (* native kernel_io_root_primitives.observe_entry *)
      let soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_6f6273657276655f656e747279 : (unit) -> ((Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Tty.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, Soma_effect.text_buffer, Net.flow, Net.t, Kernel_io.io_action, (Uint63.t) Kernel_transport.transport_action) Kernel_object_io.intrinsics -> bool -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj -> Kernel_object_io.observed_source) =
        fun a0 -> Object_io.source

      (* native kernel_io_root_primitives.wait_value *)
      let soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_776169745f76616c7565 : (unit) -> (Soma_callable_4263fedd7d5bc41aa9696f9dd06548df1216827bfcf7d2b9a067611595c22b96.t) =
        fun a0 -> wait_until

      (* native kernel_io_root_primitives.operators_value *)
      let soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_6f70657261746f72735f76616c7565 : (unit) -> (Kernel_flow_runtime.operators) =
        fun a0 -> Kernel_flow_runtime.native_operators

      (* native kernel_io_root_primitives.invalid_string_factory *)
      let soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_696e76616c69645f737472696e675f666163746f7279 : (unit) -> (unit -> unit -> string) =
        fun a0 -> (fun () -> fun () -> Stdlib.raise (Stdlib.Assert_failure (__FILE__, 140, 40)))

      (* native kernel_io_root_primitives.mirror_value *)
      let soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_6d6972726f725f76616c7565 : (unit) -> (Uint63.t -> Uint63.t -> string -> unit) =
        fun a0 -> shared_mirror_write

      (* native kernel_io_effect_provider_primitives.socket_queue *)
      let soma_native_6b65726e656c5f696f5f6566666563745f70726f76696465725f7072696d697469766573_736f636b65745f7175657565 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> ((string * Uint63.t * string)) Queue.t) =
        fun a0 -> (fun (record : Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) -> record.Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.udpq)

      (* native kernel_io_effect_provider_primitives.tty_write *)
      let soma_native_6b65726e656c5f696f5f6566666563745f70726f76696465725f7072696d697469766573_7474795f7772697465 : (unit) -> (Tty.t -> string -> unit) =
        fun a0 -> Tty.write

      (* native kernel_io_effect_provider_primitives.tty_case *)
      let soma_native_6b65726e656c5f696f5f6566666563745f70726f76696465725f7072696d697469766573_7474795f63617365 : (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind) -> (Tty.t option) =
        fun a0 -> match a0 with Kernel_objects.Layout.Tty p0 -> Some (p0) | _ -> None

      (* native kernel_io_effect_provider_primitives.tty_read *)
      let soma_native_6b65726e656c5f696f5f6566666563745f70726f76696465725f7072696d697469766573_7474795f72656164 : (unit) -> (Tty.t -> Uint63.t -> string) =
        fun a0 -> Tty.read

      (* native kernel_io_effect_provider_primitives.kind_of *)
      let soma_native_6b65726e656c5f696f5f6566666563745f70726f76696465725f7072696d697469766573_6b696e645f6f66 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind) =
        fun a0 -> (fun (record : Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj) -> record.Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.k)

      (* native kernel_io_effect_provider_primitives.map_ready *)
      let soma_native_6b65726e656c5f696f5f6566666563745f70726f76696465725f7072696d697469766573_6d61705f7265616479 : (unit) -> (((unit) Soma_variant_a4e5c39cb42f85e6915d4e2a9f191f129b212ac95e0053576e330d547a5d6ca5.t -> bool) -> (unit) Soma_variant_a4e5c39cb42f85e6915d4e2a9f191f129b212ac95e0053576e330d547a5d6ca5.t Soma_handles.promise -> bool Soma_handles.promise) =
        fun a0 -> Lwt.map

      (* native kernel_io_effect_provider_primitives.put_position *)
      let soma_native_6b65726e656c5f696f5f6566666563745f70726f76696465725f7072696d697469766573_7075745f706f736974696f6e : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj -> Uint63.t -> unit) =
        fun a0 -> (fun (record : Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj) value -> record.Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pos <- value)

      (* native kernel_io_effect_provider_primitives.read *)
      let soma_native_6b65726e656c5f696f5f6566666563745f70726f76696465725f7072696d697469766573_72656164 : (unit) -> (Vfs.node -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t Soma_handles.promise) =
        fun a0 -> Vfs.pread_guest

      (* native kernel_io_effect_provider_primitives.size *)
      let soma_native_6b65726e656c5f696f5f6566666563745f70726f76696465725f7072696d697469766573_73697a65 : (unit) -> (Vfs.node -> Uint63.t) =
        fun a0 -> Vfs.size

      (* native kernel_io_effect_provider_primitives.take *)
      let soma_native_6b65726e656c5f696f5f6566666563745f70726f76696465725f7072696d697469766573_74616b65 : (unit) -> (((string * Uint63.t * string)) Queue.t -> (string * Uint63.t * string) option) =
        fun a0 -> Queue.take_opt

      (* native kernel_io_effect_provider_primitives.build *)
      let soma_native_6b65726e656c5f696f5f6566666563745f70726f76696465725f7072696d697469766573_6275696c64 : (unit) -> ((Uint63.t -> Uint63.t -> Uint63.t Soma_handles.promise) -> (Uint63.t -> string -> Uint63.t Soma_handles.promise) -> (unit -> Uint63.t) -> (unit -> Uint63.t) -> (unit -> bool) -> (Uint63.t -> string -> unit) -> (Kernel_io.io_field -> Uint63.t -> unit) -> (Uint63.t -> string) -> (Uint63.t -> string) -> (string -> unit) -> (Uint63.t -> Uint63.t -> string) -> (unit -> unit) -> (string -> unit) -> (unit -> string option) -> (string, Uint63.t Soma_handles.promise) Soma_effect.callback -> (unit -> Uint63.t) -> (unit -> unit) -> (Uint63.t -> bool Soma_handles.promise) -> (unit, Uint63.t Soma_handles.promise) Soma_effect.callback -> Kernel_io.effects) =
        fun a0 -> Kernel_io.build_effects

      (* native kernel_io_effect_provider_primitives.inode *)
      let soma_native_6b65726e656c5f696f5f6566666563745f70726f76696465725f7072696d697469766573_696e6f6465 : (unit) -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node -> Uint63.t) =
        fun a0 -> (fun (record : Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node) -> record.Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.ino)

      (* native kernel_io_effect_provider_primitives.write *)
      let soma_native_6b65726e656c5f696f5f6566666563745f70726f76696465725f7072696d697469766573_7772697465 : (unit) -> (Vfs.node -> Uint63.t -> Bytes.t -> Uint63.t -> Uint63.t -> Uint63.t Soma_handles.promise) =
        fun a0 -> Vfs.write_bytes

      (* native kernel_io_effect_provider_primitives.buffer_append *)
      let soma_native_6b65726e656c5f696f5f6566666563745f70726f76696465725f7072696d697469766573_6275666665725f617070656e64 : (unit) -> (Soma_effect.text_buffer -> string -> unit) =
        fun a0 -> Buffer.add_string

      (* native kernel_io_effect_provider_primitives.use_setter *)
      let soma_native_6b65726e656c5f696f5f6566666563745f70726f76696465725f7072696d697469766573_7573655f736574746572 : (unit) -> ((Kernel_io.io_field, (Uint63.t, unit) Soma_effect.callback) Soma_effect.callback -> Kernel_io.io_field -> Uint63.t -> unit) =
        fun a0 -> Fun.id

      (* native kernel_io_effect_provider_primitives.writer_case *)
      let soma_native_6b65726e656c5f696f5f6566666563745f70726f76696465725f7072696d697469766573_7772697465725f63617365 : (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe option) =
        fun a0 -> match a0 with Kernel_objects.Layout.PipeW p0 -> Some (p0) | _ -> None

      (* native kernel_io_effect_provider_primitives.socket_case *)
      let soma_native_6b65726e656c5f696f5f6566666563745f70726f76696465725f7072696d697469766573_736f636b65745f63617365 : (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock option) =
        fun a0 -> match a0 with Kernel_objects.Layout.Sock p0 -> Some (p0) | _ -> None

      (* native kernel_io_effect_provider_primitives.put_generation *)
      let soma_native_6b65726e656c5f696f5f6566666563745f70726f76696465725f7072696d697469766573_7075745f67656e65726174696f6e : ((Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind) * (Uint63.t)) -> (bool) =
        fun (a0, a1) -> match a0 with Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Event record -> record.egen <- a1; true | _ -> false

      (* native kernel_io_effect_provider_primitives.buffer_clear *)
      let soma_native_6b65726e656c5f696f5f6566666563745f70726f76696465725f7072696d697469766573_6275666665725f636c656172 : (unit) -> (Soma_effect.text_buffer -> unit) =
        fun a0 -> Buffer.clear

      (* native kernel_io_effect_provider_primitives.inline_setter *)
      let soma_native_6b65726e656c5f696f5f6566666563745f70726f76696465725f7072696d697469766573_696e6c696e655f736574746572 : (unit) -> ((Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, (Uint63.t, bool) Soma_effect.callback) Soma_effect.callback -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind -> Uint63.t -> bool) =
        fun a0 -> Fun.id

      (* native kernel_io_effect_provider_primitives.assign *)
      let soma_native_6b65726e656c5f696f5f6566666563745f70726f76696465725f7072696d697469766573_61737369676e : (unit) -> ((Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj -> Uint63.t -> unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind -> Uint63.t -> bool) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind -> Uint63.t -> bool) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind -> Uint63.t -> bool) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind -> Uint63.t -> bool) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind -> Uint63.t -> bool) -> (unit -> unit) -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind -> Kernel_io.io_field -> Uint63.t -> unit) =
        fun a0 -> Kernel_io.assign_field

      (* native kernel_io_effect_provider_primitives.put_count *)
      let soma_native_6b65726e656c5f696f5f6566666563745f70726f76696465725f7072696d697469766573_7075745f636f756e74 : ((Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind) * (Uint63.t)) -> (bool) =
        fun (a0, a1) -> match a0 with Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Event record -> record.cnt <- a1; true | _ -> false

      (* native kernel_io_effect_provider_primitives.put_ticks *)
      let soma_native_6b65726e656c5f696f5f6566666563745f70726f76696465725f7072696d697469766573_7075745f7469636b73 : ((Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind) * (Uint63.t)) -> (bool) =
        fun (a0, a1) -> match a0 with Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Timer record -> record.ticks <- a1; true | _ -> false

      (* native kernel_io_effect_provider_primitives.pair_writer *)
      let soma_native_6b65726e656c5f696f5f6566666563745f70726f76696465725f7072696d697469766573_706169725f777269746572 : (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe option) =
        fun a0 -> match a0 with Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Sockpair { tx = payload; _ } -> Some payload | _ -> None

      (* native kernel_io_effect_provider_primitives.length *)
      let soma_native_6b65726e656c5f696f5f6566666563745f70726f76696465725f7072696d697469766573_6c656e677468 : (unit) -> (string -> Uint63.t) =
        fun a0 -> String.length

      (* native kernel_io_effect_provider_primitives.position *)
      let soma_native_6b65726e656c5f696f5f6566666563745f70726f76696465725f7072696d697469766573_706f736974696f6e : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj -> Uint63.t) =
        fun a0 -> (fun (record : Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj) -> record.Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pos)

      (* native kernel_io_effect_provider_primitives.after_set *)
      let soma_native_6b65726e656c5f696f5f6566666563745f70726f76696465725f7072696d697469766573_61667465725f736574 : (unit) -> (bool -> unit -> bool) =
        fun a0 -> Fun.const

      (* native kernel_io_effect_provider_primitives.as_node *)
      let soma_native_6b65726e656c5f696f5f6566666563745f70726f76696465725f7072696d697469766573_61735f6e6f6465 : (unit) -> (Vfs.node -> Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node) =
        fun a0 -> Fun.id

      (* native kernel_io_effect_provider_primitives.put_socket_error *)
      let soma_native_6b65726e656c5f696f5f6566666563745f70726f76696465725f7072696d697469766573_7075745f736f636b65745f6572726f72 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> Uint63.t -> unit) =
        fun a0 -> (fun (record : Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) value -> record.Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.serr <- value)

      (* native kernel_io_effect_provider_primitives.put_next *)
      let soma_native_6b65726e656c5f696f5f6566666563745f70726f76696465725f7072696d697469766573_7075745f6e657874 : ((Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind) * (Uint63.t)) -> (bool) =
        fun (a0, a1) -> match a0 with Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Timer record -> record.next <- a1; true | _ -> false

      (* native kernel_io_effect_provider_primitives.to_bytes *)
      let soma_native_6b65726e656c5f696f5f6566666563745f70726f76696465725f7072696d697469766573_746f5f6279746573 : (unit) -> (string -> Bytes.t) =
        fun a0 -> Bytes.unsafe_of_string

      (* native kernel_io_effect_provider_primitives.use_case *)
      let soma_native_6b65726e656c5f696f5f6566666563745f70726f76696465725f7072696d697469766573_7573655f63617365 : 'a 'b. (unit) -> (('a, 'b) Soma_effect.callback -> 'a -> 'b) =
        fun a0 -> Fun.id

      (* native kernel_io_effect_provider_primitives.put_pipe_gen *)
      let soma_native_6b65726e656c5f696f5f6566666563745f70726f76696465725f7072696d697469766573_7075745f706970655f67656e : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe -> Uint63.t -> unit) =
        fun a0 -> (fun (record : Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe) value -> record.Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pgen <- value)

      (* native kernel_io_effect_provider_primitives.file_case *)
      let soma_native_6b65726e656c5f696f5f6566666563745f70726f76696465725f7072696d697469766573_66696c655f63617365 : (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind) -> (Vfs.node option) =
        fun a0 -> match a0 with Kernel_objects.Layout.Reg p0 -> Some (p0) | _ -> None

      (* native kernel_io_effect_provider_primitives.buffer_sub *)
      let soma_native_6b65726e656c5f696f5f6566666563745f70726f76696465725f7072696d697469766573_6275666665725f737562 : (unit) -> (Soma_effect.text_buffer -> Uint63.t -> Uint63.t -> string) =
        fun a0 -> Buffer.sub

      (* native kernel_flow_provider_primitives.close *)
      let soma_native_6b65726e656c5f666c6f775f70726f76696465725f7072696d697469766573_636c6f7365 : (unit) -> (Kernel_flow_runtime.operators -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, Soma_algebraic_87999d82b553a903a47cc06ad08bbea7c3f58491a24443649ec6469e50dbbc1c.flow) Kernel_flow_runtime.close_effects -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> Soma_algebraic_87999d82b553a903a47cc06ad08bbea7c3f58491a24443649ec6469e50dbbc1c.flow -> unit) =
        fun a0 -> Kernel_flow_runtime.async_close

      (* native kernel_flow_provider_primitives.write *)
      let soma_native_6b65726e656c5f666c6f775f70726f76696465725f7072696d697469766573_7772697465 : (unit) -> (Kernel_flow_runtime.operators -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, Soma_algebraic_87999d82b553a903a47cc06ad08bbea7c3f58491a24443649ec6469e50dbbc1c.flow) Kernel_flow_runtime.queue_effects -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> string -> (bool, unit) Soma_effect.callback -> unit) =
        fun a0 -> Kernel_flow_runtime.queue_write

      (* native kernel_flow_provider_primitives.as_close *)
      let soma_native_6b65726e656c5f666c6f775f70726f76696465725f7072696d697469766573_61735f636c6f7365 : (unit) -> ((unit -> unit Soma_handles.promise) -> (unit, unit Soma_handles.promise) Soma_effect.callback) =
        fun a0 -> Fun.id

      (* native kernel_flow_provider_primitives.put_queue *)
      let soma_native_6b65726e656c5f666c6f775f70726f76696465725f7072696d697469766573_7075745f7175657565 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> unit Soma_handles.promise -> unit) =
        fun a0 -> (fun (record : Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) value -> record.Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.wq <- value)

      (* native kernel_flow_provider_primitives.write_of *)
      let soma_native_6b65726e656c5f666c6f775f70726f76696465725f7072696d697469766573_77726974655f6f66 : (unit) -> (Soma_algebraic_87999d82b553a903a47cc06ad08bbea7c3f58491a24443649ec6469e50dbbc1c.flow -> string -> (unit, string) result Soma_handles.promise) =
        fun a0 -> (fun (record : Soma_algebraic_87999d82b553a903a47cc06ad08bbea7c3f58491a24443649ec6469e50dbbc1c.flow) -> record.Soma_algebraic_87999d82b553a903a47cc06ad08bbea7c3f58491a24443649ec6469e50dbbc1c.write)

      (* native kernel_flow_provider_primitives.make_close *)
      let soma_native_6b65726e656c5f666c6f775f70726f76696465725f7072696d697469766573_6d616b655f636c6f7365 : (unit) -> ((Soma_algebraic_87999d82b553a903a47cc06ad08bbea7c3f58491a24443649ec6469e50dbbc1c.flow -> (unit, unit Soma_handles.promise) Soma_effect.callback) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> unit Soma_handles.promise) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, Soma_algebraic_87999d82b553a903a47cc06ad08bbea7c3f58491a24443649ec6469e50dbbc1c.flow) Kernel_flow_runtime.close_effects) =
        fun a0 -> Kernel_flow_runtime.make_close

      (* native kernel_flow_provider_primitives.make_queue *)
      let soma_native_6b65726e656c5f666c6f775f70726f76696465725f7072696d697469766573_6d616b655f7175657565 : (unit) -> ((Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> Soma_algebraic_87999d82b553a903a47cc06ad08bbea7c3f58491a24443649ec6469e50dbbc1c.flow option) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> unit Soma_handles.promise) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> unit Soma_handles.promise -> unit) -> (Soma_algebraic_87999d82b553a903a47cc06ad08bbea7c3f58491a24443649ec6469e50dbbc1c.flow -> string -> (unit, string) result Soma_handles.promise) -> (unit -> unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, Soma_algebraic_87999d82b553a903a47cc06ad08bbea7c3f58491a24443649ec6469e50dbbc1c.flow) Kernel_flow_runtime.queue_effects) =
        fun a0 -> Kernel_flow_runtime.make_queue

      (* native kernel_flow_provider_primitives.close_of *)
      let soma_native_6b65726e656c5f666c6f775f70726f76696465725f7072696d697469766573_636c6f73655f6f66 : (unit) -> (Soma_algebraic_87999d82b553a903a47cc06ad08bbea7c3f58491a24443649ec6469e50dbbc1c.flow -> unit -> unit Soma_handles.promise) =
        fun a0 -> (fun (record : Soma_algebraic_87999d82b553a903a47cc06ad08bbea7c3f58491a24443649ec6469e50dbbc1c.flow) -> record.Soma_algebraic_87999d82b553a903a47cc06ad08bbea7c3f58491a24443649ec6469e50dbbc1c.close)

      (* native kernel_flow_provider_primitives.queue_of *)
      let soma_native_6b65726e656c5f666c6f775f70726f76696465725f7072696d697469766573_71756575655f6f66 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> unit Soma_handles.promise) =
        fun a0 -> (fun (record : Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) -> record.Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.wq)

      (* native kernel_flow_provider_primitives.as_flow *)
      let soma_native_6b65726e656c5f666c6f775f70726f76696465725f7072696d697469766573_61735f666c6f77 : (unit) -> (Net.flow option -> Soma_algebraic_87999d82b553a903a47cc06ad08bbea7c3f58491a24443649ec6469e50dbbc1c.flow option) =
        fun a0 -> Fun.id

      (* native kernel_flow_provider_primitives.flow_of *)
      let soma_native_6b65726e656c5f666c6f775f70726f76696465725f7072696d697469766573_666c6f775f6f66 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> Net.flow option) =
        fun a0 -> (fun (record : Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) -> record.Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.flow)

      (* native vfs_storage_native.make_mem *)
      let soma_native_7666735f73746f726167655f6e6174697665_6d616b655f6d656d : ((Bytes.t) * (Uint63.t)) -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.data) =
        fun (a0, a1) -> Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.Mem { b = a0; size = a1 }

      (* native vfs_storage_native.make_error *)
      let soma_native_7666735f73746f726167655f6e6174697665_6d616b655f6572726f72 : (Uint63.t) -> (Soma_handles.exception_value) =
        fun a0 -> Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.Err a0

      (* native vfs_storage_native.raw_node *)
      let soma_native_7666735f73746f726167655f6e6174697665_7261775f6e6f6465 : (unit) -> (Uint63.t Soma_handles.reference -> Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.kind -> Uint63.t -> float -> Uint63.t -> Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node) =
        fun a0 -> (fun p0 p1 p2 p3 p4 -> ({ Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.ino = !p0; Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.kind = p1; Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.mode = p2; Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.mtime = p3; Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.nlink = p4 } : Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node))

      (* native vfs_storage_native.classify_error *)
      let soma_native_7666735f73746f726167655f6e6174697665_636c6173736966795f6572726f72 : (Soma_handles.exception_value) -> (Uint63.t option) =
        fun a0 -> match a0 with Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.Err p0 -> Some (p0) | _ -> None

      (* native vfs_storage_native.make_file *)
      let soma_native_7666735f73746f726167655f6e6174697665_6d616b655f66696c65 : (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.data) -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.kind) =
        fun a0 -> Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.File { data = a0 }

    end
    (* Generated from soma/kernel_io_root.soma and its checked .exp; do not edit. *)

    type __ = Obj.t


    let __soma_brand_unit0 = object end


    let __soma_brand_bool = object end


    let __soma_brand_nat = object end


    let __soma_brand_option = object end


    let __soma_brand_prod = object end


    let __soma_brand_list = object end


    let __soma_brand_promise = object end


    let __soma_brand_deferred = object end


    let __soma_brand_reference = object end


    let __soma_brand_exception_value = object end


    let __soma_brand_ascii = object end


    let __soma_brand_string = object end


    let __soma_brand_callback = object end


    let __soma_brand_vector = object end


    let __soma_brand_text_buffer = object end


    let __soma_brand_table = object end


    let __soma_brand_triple = object end


    let __soma_brand_progress = object end


    let __soma_brand_program = object end
    let __soma_brand_entry = object end

    type thread =
      Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread

    type terminal = Tty.t

    type flow = Net.flow

    type pipe =
      Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe

    type obj =
      Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj

    type okind =
      Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind

    type sock =
      Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock

    type flow0 =
      Soma_algebraic_87999d82b553a903a47cc06ad08bbea7c3f58491a24443649ec6469e50dbbc1c.flow

    type t =
      Soma_algebraic_87999d82b553a903a47cc06ad08bbea7c3f58491a24443649ec6469e50dbbc1c.t

    type observed = Kernel_object_io.observed_source

    type io_action = Kernel_io.io_action

    type 'a transport_action = 'a Kernel_transport.transport_action

    type net = Net.t

    type ('o, 't, 'p, 'k, 's, 'b, 'f, 'n, 'a, 'j) intrinsics =
      ('o, 't, 'p, 'k, 's, 'b, 'f, 'n, 'a, 'j) Kernel_object_io.intrinsics

    type 'p reply =
      'p Soma_variant_a4e5c39cb42f85e6915d4e2a9f191f129b212ac95e0053576e330d547a5d6ca5.t

    type effects = Kernel_io.effects

    type effects0 = Kernel_transport.effects

    type operators = Kernel_flow_runtime.operators

    type ('thread, 'receiver, 'io) io_factory =
      ('thread, 'receiver, 'io) Soma_callable_1d8acb79347ce2f88a1de8ee01a3a9f9573686beb9edeb8c9c2ff2d13137cbd9.t

    type io_source = Kernel_io.io_source

    type object_signature =
      (unit -> Uint63.t) -> (unit -> bool) -> (obj, terminal, pipe, okind, sock,
      Soma_effect.text_buffer, flow, net, io_action, Uint63.t transport_action)
      intrinsics

    (** val object_entry : (unit, object_signature) Soma_effect.callback **)

    let object_entry = Kernel_io_root_bindings.soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_6f626a6563745f656e747279

    type io_signature =
      (Uint63.t -> bool) -> (Uint63.t -> Uint63.t -> string -> unit) -> (Uint63.t
      -> string) -> (unit -> Soma_effect.text_buffer) -> (Uint63.t -> (unit ->
      unit option) -> unit reply Soma_handles.promise) -> (unit -> unit option)
      -> (unit reply -> bool) -> (unit -> Uint63.t) -> (unit -> unit) -> (unit ->
      Uint63.t Soma_handles.promise) -> (unit -> Uint63.t) -> (unit -> bool) ->
      (unit -> unit) -> (unit -> string) -> (unit -> string option) -> obj ->
      (string, Uint63.t Soma_handles.promise) Soma_effect.callback -> (unit,
      Uint63.t Soma_handles.promise) Soma_effect.callback -> effects

    (** val io_entry : (unit, io_signature) Soma_effect.callback **)

    let io_entry = Kernel_io_root_bindings.soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_696f5f656e747279

    type transport_signature =
      (Uint63.t -> string) -> (sock -> string -> (bool, unit)
      Soma_effect.callback -> unit) -> (unit -> unit) -> (unit -> unit) -> sock
      -> t option -> effects0

    (** val transport_entry : (unit, transport_signature) Soma_effect.callback **)

    let transport_entry = Kernel_io_root_bindings.soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_7472616e73706f72745f656e747279

    type queue_signature =
      operators -> (unit -> unit) -> sock -> string -> (bool, unit)
      Soma_effect.callback -> unit

    (** val queue_entry : (unit, queue_signature) Soma_effect.callback **)

    let queue_entry = Kernel_io_root_bindings.soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_71756575655f656e747279

    type intrinsics_type =
      (obj, terminal, pipe, okind, sock, Soma_effect.text_buffer, flow, net,
      io_action, Uint63.t transport_action) intrinsics

    type io_effects_type = effects

    type transport_effects_type = effects0

    type mirror_type = Uint63.t -> Uint63.t -> string -> unit

    (** val mirror_value : (unit, mirror_type) Soma_effect.callback **)

    let mirror_value = Kernel_io_root_bindings.soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_6d6972726f725f76616c7565

    type random_type = Uint63.t -> string

    (** val random_value : (unit, random_type) Soma_effect.callback **)

    let random_value = Kernel_io_root_bindings.soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_72616e646f6d5f76616c7565

    type on_wait_type = unit reply -> bool

    (** val on_wait_value : (unit, on_wait_type) Soma_effect.callback **)

    let on_wait_value = Kernel_io_root_bindings.soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_6f6e5f776169745f76616c7565

    type clock_type = unit -> Uint63.t

    (** val clock_value : (unit, clock_type) Soma_effect.callback **)

    let clock_value = Kernel_io_root_bindings.soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_636c6f636b5f76616c7565

    type notify_type = unit -> unit

    (** val notify_value : (unit, notify_type) Soma_effect.callback **)

    let notify_value = Kernel_io_root_bindings.soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_6e6f746966795f76616c7565

    type operators_type = operators

    (** val operators_value : (unit, operators_type) Soma_effect.callback **)

    let operators_value = Kernel_io_root_bindings.soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_6f70657261746f72735f76616c7565

    type object_word_type = unit -> Uint63.t

    (** val object_word_factory :
        (unit, unit -> object_word_type) Soma_effect.callback **)

    let object_word_factory = Kernel_io_root_bindings.soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_6f626a6563745f776f72645f666163746f7279

    type object_bool_type = unit -> bool

    (** val object_bool_factory :
        (unit, unit -> object_bool_type) Soma_effect.callback **)

    let object_bool_factory = Kernel_io_root_bindings.soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_6f626a6563745f626f6f6c5f666163746f7279

    type invalid_async_type = unit -> Uint63.t Soma_handles.promise

    (** val invalid_async_factory :
        (unit, unit -> invalid_async_type) Soma_effect.callback **)

    let invalid_async_factory = Kernel_io_root_bindings.soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_696e76616c69645f6173796e635f666163746f7279

    type invalid_word_type = unit -> Uint63.t

    (** val invalid_word_factory :
        (unit, unit -> invalid_word_type) Soma_effect.callback **)

    let invalid_word_factory = Kernel_io_root_bindings.soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_696e76616c69645f776f72645f666163746f7279

    type invalid_bool_type = unit -> bool

    (** val invalid_bool_factory :
        (unit, unit -> invalid_bool_type) Soma_effect.callback **)

    let invalid_bool_factory = Kernel_io_root_bindings.soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_696e76616c69645f626f6f6c5f666163746f7279

    type invalid_unit_type = unit -> unit

    (** val invalid_unit_factory :
        (unit, unit -> invalid_unit_type) Soma_effect.callback **)

    let invalid_unit_factory = Kernel_io_root_bindings.soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_696e76616c69645f756e69745f666163746f7279

    type invalid_string_type = unit -> string

    (** val invalid_string_factory :
        (unit, unit -> invalid_string_type) Soma_effect.callback **)

    let invalid_string_factory = Kernel_io_root_bindings.soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_696e76616c69645f737472696e675f666163746f7279

    type invalid_packet_type = unit -> string option

    (** val invalid_packet_factory :
        (unit, unit -> invalid_packet_type) Soma_effect.callback **)

    let invalid_packet_factory = Kernel_io_root_bindings.soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_696e76616c69645f7061636b65745f666163746f7279

    type queue_invalid_type = unit -> unit

    (** val queue_invalid_factory :
        (unit, unit -> queue_invalid_type) Soma_effect.callback **)

    let queue_invalid_factory = Kernel_io_root_bindings.soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_71756575655f696e76616c69645f666163746f7279

    type transport_invalid_type = unit -> unit

    (** val transport_invalid_factory :
        (unit, unit -> transport_invalid_type) Soma_effect.callback **)

    let transport_invalid_factory = Kernel_io_root_bindings.soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_7472616e73706f72745f696e76616c69645f666163746f7279

    (** val shared_value :
        (unit, (Uint63.t, (Uint63.t, Uint63.t, Uint63.t) Soma_effect.triple list)
        Soma_effect.table) Soma_effect.callback **)

    let shared_value = Kernel_io_root_bindings.soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_7368617265645f76616c7565

    (** val member :
        (unit, (Uint63.t, (Uint63.t, Uint63.t, Uint63.t) Soma_effect.triple list)
        Soma_effect.table -> Uint63.t -> bool) Soma_effect.callback **)

    let member = Kernel_io_root_bindings.soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_6d656d626572

    (** val buffer_entry :
        (unit, intrinsics_type -> bool -> obj -> Soma_effect.text_buffer)
        Soma_effect.callback **)

    let buffer_entry = Kernel_io_root_bindings.soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_6275666665725f656e747279

    (** val ready_entry :
        (unit, intrinsics_type -> bool -> obj -> unit option) Soma_effect.callback **)

    let ready_entry = Kernel_io_root_bindings.soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_72656164795f656e747279

    (** val observe_entry :
        (unit, intrinsics_type -> bool -> obj -> observed) Soma_effect.callback **)

    let observe_entry = Kernel_io_root_bindings.soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_6f6273657276655f656e747279

    (** val source_entry : (unit, observed -> io_source) Soma_effect.callback **)

    let source_entry = Kernel_io_root_bindings.soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_736f757263655f656e747279

    type wait_call =
      Soma_callable_4263fedd7d5bc41aa9696f9dd06548df1216827bfcf7d2b9a067611595c22b96.t

    (** val wait_value : (unit, wait_call) Soma_effect.callback **)

    let wait_value = Kernel_io_root_bindings.soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_776169745f76616c7565

    (** val invoke_wait :
        (unit, wait_call -> Uint63.t option -> thread -> (unit -> unit option) ->
        unit reply Soma_handles.promise) Soma_effect.callback **)

    let invoke_wait = Kernel_io_root_bindings.soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_696e766f6b655f77616974

    type source_call =
      Soma_callable_a5873fda5e0bbbcbd357ec946f2ca7917431f346893d48952dd16ff28f50b4e3.t

    (** val label_source :
        (bool -> obj -> io_source, source_call) Soma_effect.callback **)

    let label_source = Kernel_io_root_bindings.soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_6c6162656c5f736f75726365

    (** val label_io :
        (thread -> obj -> bool -> (string, Uint63.t Soma_handles.promise)
        Soma_effect.callback -> (unit, Uint63.t Soma_handles.promise)
        Soma_effect.callback -> io_effects_type, (thread, obj, io_effects_type)
        io_factory) Soma_effect.callback **)

    let label_io = Kernel_io_root_bindings.soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_6c6162656c5f696f

    type memory = Kernel_io.memory

    (** val zero_value :
        (unit, Uint63.t -> Uint63.t -> Uint63.t -> unit) Soma_effect.callback **)

    let zero_value = Kernel_io_root_bindings.soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_7a65726f5f76616c7565

    (** val poke_value :
        (unit, Uint63.t -> string -> unit) Soma_effect.callback **)

    let poke_value = Kernel_io_root_bindings.soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_706f6b655f76616c7565

    (** val store_value :
        (unit, Uint63.t -> Uint63.t -> unit) Soma_effect.callback **)

    let store_value = Kernel_io_root_bindings.soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_73746f72655f76616c7565

    (** val memory_entry :
        (unit, (Uint63.t -> Uint63.t -> Uint63.t -> unit) -> (Uint63.t -> string
        -> unit) -> (Uint63.t -> Uint63.t -> unit) -> memory) Soma_effect.callback **)

    let memory_entry = Kernel_io_root_bindings.soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_6d656d6f72795f656e747279

    (** val perform_entry :
        (unit, memory -> io_effects_type -> io_action -> Uint63.t
        Soma_handles.promise) Soma_effect.callback **)

    let perform_entry = Kernel_io_root_bindings.soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_706572666f726d5f656e747279

    (** val transport_perform :
        (unit, transport_effects_type -> Uint63.t transport_action -> Uint63.t)
        Soma_effect.callback **)

    let transport_perform = Kernel_io_root_bindings.soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_7472616e73706f72745f706572666f726d

    type ('o, 't, 'p, 'k, 's, 'b, 'f, 'n, 'a, 'j, 'th, 'i, 'r) object_effects =
      ('o, 't, 'p, 'k, 's, 'b, 'f, 'n, 'a, 'j, 'th, 'i, 'r) Kernel_object_io.effects

    (** val effects_entry :
        (unit, intrinsics_type -> (thread, obj, io_effects_type) io_factory ->
        (io_effects_type -> io_action -> Uint63.t Soma_handles.promise) -> (sock
        -> t option -> transport_effects_type) -> (transport_effects_type ->
        Uint63.t transport_action -> Uint63.t) -> (obj, terminal, pipe, okind,
        sock, Soma_effect.text_buffer, flow0, t, io_action, Uint63.t
        transport_action, thread, io_effects_type, transport_effects_type)
        object_effects) Soma_effect.callback **)

    let effects_entry = Kernel_io_root_bindings.soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_656666656374735f656e747279

    (** val read_entry :
        (unit, (obj, terminal, pipe, okind, sock, Soma_effect.text_buffer, flow0,
        t, io_action, Uint63.t transport_action, thread, io_effects_type,
        transport_effects_type) object_effects -> thread -> obj -> Uint63.t ->
        Uint63.t -> Uint63.t Soma_handles.promise) Soma_effect.callback **)

    let read_entry = Kernel_io_root_bindings.soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_726561645f656e747279

    (** val write_entry :
        (unit, (obj, terminal, pipe, okind, sock, Soma_effect.text_buffer, flow0,
        t, io_action, Uint63.t transport_action, thread, io_effects_type,
        transport_effects_type) object_effects -> thread -> obj -> string ->
        Uint63.t Soma_handles.promise) Soma_effect.callback **)

    let write_entry = Kernel_io_root_bindings.soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_77726974655f656e747279

    (** val send_entry :
        (unit, (obj, terminal, pipe, okind, sock, Soma_effect.text_buffer, flow0,
        t, io_action, Uint63.t transport_action, thread, io_effects_type,
        transport_effects_type) object_effects -> thread -> sock -> obj -> string
        -> (string * Uint63.t) option -> Uint63.t Soma_handles.promise)
        Soma_effect.callback **)

    let send_entry = Kernel_io_root_bindings.soma_native_6b65726e656c5f696f5f726f6f745f7072696d697469766573_73656e645f656e747279

    (** val body :
        ((obj, terminal, pipe, okind, sock, Soma_effect.text_buffer, flow, net,
        io_action, Uint63.t transport_action)
        intrinsics * (source_call * ((thread, obj, io_effects_type)
        io_factory * ((sock -> string -> (bool, unit) Soma_effect.callback ->
        unit) * ((sock -> t option -> effects0) * ((obj, terminal, pipe, okind,
        sock, Soma_effect.text_buffer, flow0, t, io_action, Uint63.t
        transport_action, thread, io_effects_type, transport_effects_type)
        object_effects * ((thread -> obj -> Uint63.t -> Uint63.t -> Uint63.t
        Soma_handles.promise) * ((thread -> obj -> string -> Uint63.t
        Soma_handles.promise) * (thread -> sock -> obj -> string ->
        (string * Uint63.t) option -> Uint63.t Soma_handles.promise)))))))))
        Soma_effect.entry **)

    let body =
      Soma_effect.export (Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic object_entry), (Obj.magic ()))), (fun object_entry0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic io_entry),
        (Obj.magic ()))), (fun io_entry0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic transport_entry),
        (Obj.magic ()))), (fun transport_entry0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic queue_entry), (Obj.magic ()))),
        (fun queue_entry0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic mirror_value), (Obj.magic ()))), (fun mirror_value0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic random_value),
        (Obj.magic ()))), (fun random_value0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic on_wait_value), (Obj.magic ()))),
        (fun on_wait_value0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic clock_value), (Obj.magic ()))), (fun clock_value0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic notify_value),
        (Obj.magic ()))), (fun notify_value0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic operators_value),
        (Obj.magic ()))), (fun operators_value0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic object_word_factory),
        (Obj.magic ()))), (fun object_word_factory0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic object_bool_factory),
        (Obj.magic ()))), (fun object_bool_factory0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic invalid_async_factory),
        (Obj.magic ()))), (fun invalid_async_factory0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic invalid_word_factory),
        (Obj.magic ()))), (fun invalid_word_factory0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic invalid_bool_factory),
        (Obj.magic ()))), (fun invalid_bool_factory0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic invalid_unit_factory),
        (Obj.magic ()))), (fun invalid_unit_factory0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic invalid_string_factory),
        (Obj.magic ()))), (fun invalid_string_factory0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic invalid_packet_factory),
        (Obj.magic ()))), (fun invalid_packet_factory0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic queue_invalid_factory),
        (Obj.magic ()))), (fun queue_invalid_factory0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic transport_invalid_factory),
        (Obj.magic ()))), (fun transport_invalid_factory0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic shared_value), (Obj.magic ()))),
        (fun shared_value0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic member), (Obj.magic ()))), (fun member0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic buffer_entry), (Obj.magic ()))),
        (fun buffer_entry0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic ready_entry), (Obj.magic ()))), (fun ready_entry0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic observe_entry),
        (Obj.magic ()))), (fun observe_entry0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic source_entry), (Obj.magic ()))),
        (fun source_entry0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic wait_value), (Obj.magic ()))), (fun wait_value0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic invoke_wait),
        (Obj.magic ()))), (fun invoke_wait0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic zero_value), (Obj.magic ()))),
        (fun zero_value0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic poke_value), (Obj.magic ()))), (fun poke_value0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic store_value),
        (Obj.magic ()))), (fun store_value0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic memory_entry), (Obj.magic ()))),
        (fun memory_entry0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic perform_entry), (Obj.magic ()))), (fun perform_entry0 ->
        Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic transport_perform), (Obj.magic ()))),
        (fun transport_perform0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic effects_entry), (Obj.magic ()))), (fun effects_entry0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic read_entry),
        (Obj.magic ()))), (fun read_entry0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic write_entry), (Obj.magic ()))),
        (fun write_entry0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic send_entry), (Obj.magic ()))), (fun send_entry0 ->
        let wait_for = Obj.magic invoke_wait0 wait_value0 in
        let object_bool = Obj.magic object_bool_factory0 () in
        let object_word = Obj.magic object_word_factory0 () in
        let native = Obj.magic object_entry0 object_word object_bool in
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic label_source),
        (Obj.magic (fun write owner ->
          Obj.magic source_entry0 (Obj.magic observe_entry0 native write owner))))),
        (fun source -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic label_io),
        (Obj.magic (fun th owner write send retry ->
          let packet = Obj.magic invalid_packet_factory0 () in
          let string0 = Obj.magic invalid_string_factory0 () in
          let unit1 = Obj.magic invalid_unit_factory0 () in
          let bool0 = Obj.magic invalid_bool_factory0 () in
          let word = Obj.magic invalid_word_factory0 () in
          let async = Obj.magic invalid_async_factory0 () in
          let ready = fun _ -> Obj.magic ready_entry0 native write owner in
          let wait = fun deadline condition ->
            wait_for (Some deadline) th condition
          in
          let buffer = fun _ -> Obj.magic buffer_entry0 native write owner in
          let member1 = Obj.magic member0 shared_value0 in
          Obj.magic io_entry0 member1 mirror_value0 random_value0 buffer wait
            ready on_wait_value0 clock_value0 notify_value0 async word bool0
            unit1 string0 packet owner send retry)))),
        (fun io ->
        let queue =
          Obj.magic queue_entry0 operators_value0
            (Obj.magic queue_invalid_factory0 ())
        in
        let transport =
          Obj.magic transport_entry0 random_value0 queue notify_value0
            (Obj.magic transport_invalid_factory0 ())
        in
        let memory0 = Obj.magic memory_entry0 zero_value0 poke_value0 store_value0
        in
        let perform = Obj.magic perform_entry0 memory0 in
        let effects1 =
          Obj.magic effects_entry0 native io perform transport transport_perform0
        in
        let read = fun th owner address length ->
          Obj.magic read_entry0 effects1 th owner address length
        in
        let write = fun th owner data ->
          Obj.magic write_entry0 effects1 th owner data
        in
        let send = fun th socket owner data destination ->
          Obj.magic send_entry0 effects1 th socket owner data destination
        in
        Soma_effect.return (native, ((Obj.magic source), ((Obj.magic io), (queue,
        (transport, (effects1, (read, (write, send)))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))

    (** val soma_main :
        unit -> ((obj, terminal, pipe, okind, sock, Soma_effect.text_buffer,
        flow, net, io_action, Uint63.t transport_action)
        intrinsics * (source_call * ((thread, obj, io_effects_type)
        io_factory * ((sock -> string -> (bool, unit) Soma_effect.callback ->
        unit) * ((sock -> t option -> effects0) * ((obj, terminal, pipe, okind,
        sock, Soma_effect.text_buffer, flow0, t, io_action, Uint63.t
        transport_action, thread, io_effects_type, transport_effects_type)
        object_effects * ((thread -> obj -> Uint63.t -> Uint63.t -> Uint63.t
        Soma_handles.promise) * ((thread -> obj -> string -> Uint63.t
        Soma_handles.promise) * (thread -> sock -> obj -> string ->
        (string * Uint63.t) option -> Uint63.t Soma_handles.promise)))))))))
        Soma_effect.entry **)

    let soma_main _ =
      body

  end in
  Checked.body
(* END SOMA GENERATED KERNEL IO ASSEMBLY *)

(* ---------------- filesystem primitives ---------------- *)

module Filesystem = Kernel_filesystem
(* Individual effects for syscall I/O; control and Vector policy compose in Source. *)
let sysio_effects =
  Kernel_file_providers.syscall_io get_fd trace
    (Kernel_file_providers.stderr_report Log.info)
    obj_read obj_write shared_maps sysio_mirror_effects mkobj install_fd

module Filesystem_runtime = Kernel_filesystem.NativeBindings
let filesystem_native = Kernel_file_providers.filesystem_intrinsics
let filesystem_effects, filesystem_configure =
  Kernel_file_providers.filesystem reg Guest.r_sp get_fd mkobj console_tty real_s install_fd apply_abi_writes
let filesystem_perform action = Filesystem.native_perform filesystem_effects action
(* ---------------- memory ---------------- *)

let add_map, (remove_range, map_len_at) = Kernel_shared_maps.process_maps Mem.release

(* ---------------- fixed-address images ----------------

   An ET_EXEC program must sit at its link address.  The first process to
   run it maps it there; a later process running the same file (Bun's
   `claude` re-executes itself, e.g. as its embedded ripgrep) shares the
   read-only segments and gets a private page table whose writable range
   maps to frames of its own (Guest.space_new).  The span stays reserved
   until the last process using it is gone. *)

type fimg = Kernel_image_provider.Layout.fimg = {
  span : int * int;
  segs : (int * int * bool) list;
  mutable refs : int;
}

(* BEGIN SOMA GENERATED KERNEL IMAGE MAPPING ASSEMBLY *)
let (fixed_images, (in_resv, ((allocate_memory, ((hvm_frame, (hvm_page, hvm_release)), (ensure_hvm, make_cow_child))), (resv_remove, (image_effects, ((release_all, (leave_fixed, (drop_space, claim_fixed))), (mapping_state, (mapping_high_log, mapping_effects)))))))) =
  let module Checked : sig
    (* Generated from soma/kernel_image_mapping_root.soma and its checked .exp; do not edit. *)

    type __ = Obj.t


    val __soma_brand_unit0 : < >


    val __soma_brand_bool : < >


    val __soma_brand_nat : < >


    val __soma_brand_option : < >


    val __soma_brand_prod : < >


    val __soma_brand_list : < >


    val __soma_brand_promise : < >


    val __soma_brand_deferred : < >


    val __soma_brand_reference : < >


    val __soma_brand_exception_value : < >


    val __soma_brand_ascii : < >


    val __soma_brand_string : < >


    val __soma_brand_callback : < >


    val __soma_brand_vector : < >


    val __soma_brand_text_buffer : < >


    val __soma_brand_table : < >


    val __soma_brand_triple : < >


    val __soma_brand_progress : < >


    val __soma_brand_program : < >
    val __soma_brand_entry : < >

    type descriptor = Kernel_objects.Layout.fd

    type proc =
      Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc

    type hvm =
      Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm

    type node =
      Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node

    type fimg =
      Soma_algebraic_6b0f11d99f5b8d368f1bad6dea0ace4b4d5f03dafc65100a84e5e0ebbb3069e7.fimg

    type child_factory =
      Soma_callable_22b752cd65b985ae42baf483757655d02945bbb2432fcf7c060e7d8eefe31454.t

    type outcome = Kernel_image.image_result

    type 'f effects = 'f Kernel_image.effects

    type claim_result =
      Soma_variant_c91be53eef1c98edc9a079d191cbf668c082f838d91317d751f22da5f4cf2bb0.t

    type memory_operations = Kernel_image.memory_operations

    type image_claim =
      Soma_callable_abc636557e43cd292da527b58dd5a97466230dc23e20b6e408d2bd6eb387577e.t

    type mapping_state = Kernel_mapping.mapping_state

    type 'n effects0 = 'n Kernel_mapping.effects

    type image_output =
      Soma_callable_73e6dc5ae261e01d50c8ae0686d53178913e1dc6cc4828b216bce270d3524336.t

    type reservation_output =
      Soma_callable_abb9e8bd73e0049954017622d892f76dc1a597f773085f810c7b6f6d3ae84d3e.t

    type images_entry_signature = unit -> (Uint63.t, fimg) Soma_effect.table

    val images_entry : (unit, images_entry_signature) Soma_effect.callback

    type inside_value_signature = hvm -> Uint63.t -> bool

    val inside_value : (unit, inside_value_signature) Soma_effect.callback

    type memory_entry_signature =
      (unit -> Uint63.t option) -> (Uint63.t, Uint63.t option)
      Soma_effect.callback * (((hvm -> Uint63.t) * ((proc -> Uint63.t ->
      Uint63.t) * (hvm -> Uint63.t -> Uint63.t -> Uint63.t -> unit))) * ((proc ->
      hvm) * child_factory))

    val memory_entry : (unit, memory_entry_signature) Soma_effect.callback

    type remove_value_signature = hvm -> Uint63.t -> Uint63.t -> unit

    val remove_value : (unit, remove_value_signature) Soma_effect.callback

    type image_entry_signature =
      (Uint63.t, fimg) Soma_effect.table -> (Uint63.t -> Uint63.t -> bool) ->
      (Uint63.t -> Uint63.t option) -> (Uint63.t -> Uint63.t -> unit) ->
      (Uint63.t -> Uint63.t -> bool) -> (Uint63.t -> Uint63.t ->
      (Uint63.t * Uint63.t) list) -> (proc -> Uint63.t -> Uint63.t -> unit) ->
      (proc -> Uint63.t -> Uint63.t) -> (proc -> Uint63.t -> Uint63.t -> Uint63.t
      -> Uint63.t -> unit) -> (proc -> Uint63.t -> Uint63.t -> Uint63.t ->
      Uint63.t -> unit) -> proc -> fimg effects

    val image_entry : (unit, image_entry_signature) Soma_effect.callback

    type image_api_signature =
      memory_operations -> (proc -> fimg effects) -> ((proc -> Uint63.t
      list) * ((proc -> (Uint63.t * Uint63.t) list) * (proc ->
      Uint63.t * ((Uint63.t * (Uint63.t * Uint63.t) list)
      option * ((Uint63.t * Uint63.t) * Uint63.t) option)))) -> ((Uint63.t,
      Uint63.t, bool) Soma_effect.triple list -> ((Uint63.t * Uint63.t) * bool)
      list) -> (proc -> outcome -> claim_result) -> (proc -> unit) * ((proc ->
      unit) * ((proc -> unit) * image_claim))

    val image_api : (unit, image_api_signature) Soma_effect.callback

    type image_state_signature =
      (proc -> Uint63.t list) * ((proc -> (Uint63.t * Uint63.t) list) * (proc ->
      Uint63.t * ((Uint63.t * (Uint63.t * Uint63.t) list)
      option * ((Uint63.t * Uint63.t) * Uint63.t) option)))

    val image_state : (unit, image_state_signature) Soma_effect.callback

    type image_segments_signature =
      (Uint63.t, Uint63.t, bool) Soma_effect.triple list ->
      ((Uint63.t * Uint63.t) * bool) list

    val image_segments : (unit, image_segments_signature) Soma_effect.callback

    type image_claim_signature = proc -> outcome -> claim_result

    val image_claim0 : (unit, image_claim_signature) Soma_effect.callback

    type mapping_state_signature = proc -> mapping_state

    val mapping_state0 : (unit, mapping_state_signature) Soma_effect.callback

    type mapping_entry_signature =
      (Uint63.t, (Uint63.t, Uint63.t, Uint63.t) Soma_effect.triple list)
      Soma_effect.table -> bool Soma_handles.reference -> (Uint63.t -> Uint63.t
      -> bool) -> (Uint63.t -> Uint63.t -> bool) -> (Uint63.t -> Uint63.t option)
      -> (proc -> Uint63.t -> descriptor option) -> (Uint63.t -> Uint63.t ->
      Uint63.t -> Uint63.t option) -> (proc -> Uint63.t -> Uint63.t -> unit) ->
      (proc -> Uint63.t -> Uint63.t -> unit) -> (proc -> hvm) -> (hvm -> Uint63.t
      -> Uint63.t -> Uint63.t -> unit) -> (hvm -> Uint63.t -> Uint63.t -> unit)
      -> (proc -> Uint63.t -> Uint63.t -> unit) -> (Uint63.t -> Uint63.t ->
      Uint63.t -> unit) -> (Uint63.t -> Uint63.t -> Uint63.t -> unit) -> (unit ->
      unit) -> (unit -> hvm) -> proc -> node effects0

    val mapping_entry : (unit, mapping_entry_signature) Soma_effect.callback

    type shared_log_entry_signature =
      ((image_output, unit) Soma_effect.callback -> unit) -> proc -> Uint63.t ->
      Uint63.t -> Uint63.t -> Uint63.t -> unit

    val shared_log_entry : (unit, shared_log_entry_signature) Soma_effect.callback

    type private_log_entry_signature =
      ((image_output, unit) Soma_effect.callback -> unit) -> proc -> Uint63.t ->
      Uint63.t -> Uint63.t -> Uint63.t -> unit

    val private_log_entry :
      (unit, private_log_entry_signature) Soma_effect.callback

    type high_log_entry_signature =
      ((reservation_output, unit) Soma_effect.callback -> unit) -> proc ->
      Uint63.t -> Uint63.t -> unit

    val high_log_entry : (unit, high_log_entry_signature) Soma_effect.callback

    type is_free_type = Uint63.t -> Uint63.t -> bool

    val is_free : (unit, is_free_type) Soma_effect.callback

    type release_type = Uint63.t -> Uint63.t -> unit

    val release : (unit, release_type) Soma_effect.callback

    type reserve_type = Uint63.t -> Uint63.t -> bool

    val reserve : (unit, reserve_type) Soma_effect.callback

    type holes_type = Uint63.t -> Uint63.t -> (Uint63.t * Uint63.t) list

    val holes : (unit, holes_type) Soma_effect.callback

    type add_map_type = proc -> Uint63.t -> Uint63.t -> unit

    val add_map : (unit, add_map_type) Soma_effect.callback

    type image_memory_type = memory_operations

    val image_memory : (unit, image_memory_type) Soma_effect.callback

    type shared_type =
      (Uint63.t, (Uint63.t, Uint63.t, Uint63.t) Soma_effect.triple list)
      Soma_effect.table

    val shared : (unit, shared_type) Soma_effect.callback

    type trace_type = bool Soma_handles.reference

    val trace : (unit, trace_type) Soma_effect.callback

    type get_fd_type = proc -> Uint63.t -> descriptor option

    val get_fd : (unit, get_fd_type) Soma_effect.callback

    type shared_lookup_type = Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t option

    val shared_lookup : (unit, shared_lookup_type) Soma_effect.callback

    type remove_range_type = proc -> Uint63.t -> Uint63.t -> unit

    val remove_range : (unit, remove_range_type) Soma_effect.callback

    type memmove_type = Uint63.t -> Uint63.t -> Uint63.t -> unit

    val memmove : (unit, memmove_type) Soma_effect.callback

    type memset_type = Uint63.t -> Uint63.t -> Uint63.t -> unit

    val memset : (unit, memset_type) Soma_effect.callback

    type sync_type = unit -> unit

    val sync : (unit, sync_type) Soma_effect.callback

    type shared_logger_type = (image_output, unit) Soma_effect.callback -> unit

    val shared_logger : (unit, shared_logger_type) Soma_effect.callback

    type private_logger_type = (image_output, unit) Soma_effect.callback -> unit

    val private_logger : (unit, private_logger_type) Soma_effect.callback

    type high_logger_type =
      (reservation_output, unit) Soma_effect.callback -> unit

    val high_logger : (unit, high_logger_type) Soma_effect.callback

    type missing_memory_type = unit -> Uint63.t option

    val missing_memory : (unit, unit -> missing_memory_type) Soma_effect.callback

    val missing_mapping : (unit, unit -> unit -> hvm) Soma_effect.callback

    val borrow_allocator :
      (unit, (Uint63.t, Uint63.t option) Soma_effect.callback -> Uint63.t ->
      Uint63.t option) Soma_effect.callback

    val body :
      ((Uint63.t, fimg) Soma_effect.table * (inside_value_signature * (((Uint63.t
      -> Uint63.t option) * (((hvm -> Uint63.t) * ((proc -> Uint63.t ->
      Uint63.t) * (hvm -> Uint63.t -> Uint63.t -> Uint63.t -> unit))) * ((proc ->
      hvm) * child_factory))) * (remove_value_signature * ((proc -> fimg
      effects) * (((proc -> unit) * ((proc -> unit) * ((proc ->
      unit) * image_claim))) * (mapping_state_signature * ((proc -> Uint63.t ->
      Uint63.t -> unit) * (proc -> node effects0))))))))) Soma_effect.entry

    val soma_main :
      unit -> ((Uint63.t, fimg)
      Soma_effect.table * (inside_value_signature * (((Uint63.t -> Uint63.t
      option) * (((hvm -> Uint63.t) * ((proc -> Uint63.t -> Uint63.t) * (hvm ->
      Uint63.t -> Uint63.t -> Uint63.t -> unit))) * ((proc ->
      hvm) * child_factory))) * (remove_value_signature * ((proc -> fimg
      effects) * (((proc -> unit) * ((proc -> unit) * ((proc ->
      unit) * image_claim))) * (mapping_state_signature * ((proc -> Uint63.t ->
      Uint63.t -> unit) * (proc -> node effects0))))))))) Soma_effect.entry

  end = struct
    module Kernel_image_mapping_root_bindings = struct
      (* Generated by Soma (toplevel/somaOcamlBindings.ml). *)
      (* Each value that a .definition declares, at its declared type. *)

      (* native vfs_storage_native.make_mem *)
      let soma_native_7666735f73746f726167655f6e6174697665_6d616b655f6d656d : ((Bytes.t) * (Uint63.t)) -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.data) =
        fun (a0, a1) -> Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.Mem { b = a0; size = a1 }

      (* native vfs_storage_native.make_error *)
      let soma_native_7666735f73746f726167655f6e6174697665_6d616b655f6572726f72 : (Uint63.t) -> (Soma_handles.exception_value) =
        fun a0 -> Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.Err a0

      (* native vfs_storage_native.raw_node *)
      let soma_native_7666735f73746f726167655f6e6174697665_7261775f6e6f6465 : (unit) -> (Uint63.t Soma_handles.reference -> Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.kind -> Uint63.t -> float -> Uint63.t -> Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node) =
        fun a0 -> (fun p0 p1 p2 p3 p4 -> ({ Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.ino = !p0; Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.kind = p1; Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.mode = p2; Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.mtime = p3; Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.nlink = p4 } : Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node))

      (* native vfs_storage_native.classify_error *)
      let soma_native_7666735f73746f726167655f6e6174697665_636c6173736966795f6572726f72 : (Soma_handles.exception_value) -> (Uint63.t option) =
        fun a0 -> match a0 with Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.Err p0 -> Some (p0) | _ -> None

      (* native vfs_storage_native.make_file *)
      let soma_native_7666735f73746f726167655f6e6174697665_6d616b655f66696c65 : (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.data) -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.kind) =
        fun a0 -> Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.File { data = a0 }

      (* native kernel_runtime_logging_primitives.thread_owner *)
      let soma_native_6b65726e656c5f72756e74696d655f6c6f6767696e675f7072696d697469766573_7468726561645f6f776e6572 : (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) =
        fun a0 -> a0.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc

      (* native kernel_runtime_logging_primitives.proc_state *)
      let soma_native_6b65726e656c5f72756e74696d655f6c6f6767696e675f7072696d697469766573_70726f635f7374617465 : (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> a0.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.process_state

      (* native kernel_runtime_logging_primitives.print_result *)
      let soma_native_6b65726e656c5f72756e74696d655f6c6f6767696e675f7072696d697469766573_7072696e745f726573756c74 : ((Soma_callable_d9797b88b38862c72276d20adfa0d8a5240aa2d7749012812ace898ba2a6d1f5.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * (Uint63.t)))))))) -> (unit) =
        fun (a0, (a1, (a2, (a3, (a4, (a5, (a6, a7))))))) -> Fun.id a0 "[%d/%d] sys %d(%#x, %#x, %#x) = %d" a1 a2 a3 a4 a5 a6 a7

      (* native kernel_runtime_logging_primitives.print_signal *)
      let soma_native_6b65726e656c5f72756e74696d655f6c6f6767696e675f7072696d697469766573_7072696e745f7369676e616c : ((Soma_callable_4fbe656905574fb0df586d72305e649b87314bc840afa9315f4915a755d3afaf.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * (Uint63.t)))))) -> (unit) =
        fun (a0, (a1, (a2, (a3, (a4, a5))))) -> Fun.id a0 "[%d/%d] signal %d at pc=%#x addr=%#x" a1 a2 a3 a4 a5

      (* native kernel_runtime_logging_primitives.process_id *)
      let soma_native_6b65726e656c5f72756e74696d655f6c6f6767696e675f7072696d697469766573_70726f636573735f6964 : (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) -> (Uint63.t) =
        fun a0 -> Kernel_process.read_pid a0

      (* native kernel_runtime_logging_primitives.format_console *)
      let soma_native_6b65726e656c5f72756e74696d655f6c6f6767696e675f7072696d697469766573_666f726d61745f636f6e736f6c65 : ((string) * ((Uint63.t) * (string))) -> (string) =
        fun (a0, (a1, a2)) -> Printf.sprintf "%s[kykeon] guest killed by signal %d; see log above%s" a0 a1 a2

      (* native kernel_runtime_logging_primitives.thread_id *)
      let soma_native_6b65726e656c5f72756e74696d655f6c6f6767696e675f7072696d697469766573_7468726561645f6964 : (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) -> (Uint63.t) =
        fun a0 -> a0.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.tid

      (* native kernel_runtime_logging_primitives.print_dump *)
      let soma_native_6b65726e656c5f72756e74696d655f6c6f6767696e675f7072696d697469766573_7072696e745f64756d70 : ((Soma_callable_9ee31bf6db74ea3f9fadda3e7e74e5184f590c4b7c17f2d52aff51f53c051b15.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * (Uint63.t))))))))))) -> (unit) =
        fun (a0, (a1, (a2, (a3, (a4, (a5, (a6, (a7, (a8, (a9, a10)))))))))) -> Fun.id a0 "[%d/%d] fault: esr=%#x far=%#x pc=%#x sp=%#x lr=%#x x0=%#x x1=%#x x2=%#x" a1 a2 a3 a4 a5 a6 a7 a8 a9 a10

      (* native kernel_runtime_logging_primitives.explain *)
      let soma_native_6b65726e656c5f72756e74696d655f6c6f6767696e675f7072696d697469766573_6578706c61696e : (Soma_handles.exception_value) -> (string) =
        fun a0 -> Printexc.to_string a0

      (* native kernel_runtime_logging_primitives.print_block *)
      let soma_native_6b65726e656c5f72756e74696d655f6c6f6767696e675f7072696d697469766573_7072696e745f626c6f636b : ((Soma_callable_cf2467c4272ef4d24b6405ab8fcb4a845da3443426e6f3b8e1d1babdb1606d43.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * (Uint63.t))))))) -> (unit) =
        fun (a0, (a1, (a2, (a3, (a4, (a5, a6)))))) -> Fun.id a0 "[%d/%d] blocks in sys %d(%#x, %#x, %#x)" a1 a2 a3 a4 a5 a6

      (* native kernel_runtime_logging_primitives.print_error *)
      let soma_native_6b65726e656c5f72756e74696d655f6c6f6767696e675f7072696d697469766573_7072696e745f6572726f72 : ((Soma_callable_52216d5cfb6c600307e02a23e33b79007730fd7cef643e44e5c362ba722ce224.t) * ((Uint63.t) * ((Uint63.t) * (string)))) -> (unit) =
        fun (a0, (a1, (a2, a3))) -> Fun.id a0 "[%d] syscall %d raised %s" a1 a2 a3

      (* native kernel_proc_layout_native.read_process_state *)
      let soma_native_6b65726e656c5f70726f635f6c61796f75745f6e6174697665_726561645f70726f636573735f7374617465 : (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> a0.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.process_state

      (* native kernel_proc_layout_native.read_owned_span *)
      let soma_native_6b65726e656c5f70726f635f6c61796f75745f6e6174697665_726561645f6f776e65645f7370616e : (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) -> (((Uint63.t * Uint63.t) * Uint63.t) option) =
        fun a0 -> a0.Kernel_process.proc_owned_space

      (* native kernel_memory_root_primitives.page_for *)
      let soma_native_6b65726e656c5f6d656d6f72795f726f6f745f7072696d697469766573_706167655f666f72 : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm) Kernel_memory.effects -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> Uint63.t) =
        fun a0 -> Kernel_shared_maps.page_for

      (* native kernel_memory_root_primitives.make_high *)
      let soma_native_6b65726e656c5f6d656d6f72795f726f6f745f7072696d697469766573_6d616b655f68696768 : (unit) -> (Uint63.t -> Uint63.t -> (unit -> Uint63.t) -> (Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t) -> (Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t) -> (Uint63.t -> (Uint63.t, Uint63.t) Soma_effect.table) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> Uint63.t) -> Soma_handles.exception_value -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, ((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state, Guest.space) Kernel_high_init.operations) =
        fun a0 -> Kernel_high_provider.make_operations

      (* native kernel_memory_root_primitives.frame_for *)
      let soma_native_6b65726e656c5f6d656d6f72795f726f6f745f7072696d697469766573_6672616d655f666f72 : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm) Kernel_memory.effects -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm -> Uint63.t) =
        fun a0 -> Kernel_memory.frame_for

      (* native kernel_memory_root_primitives.borrow_alloc *)
      let soma_native_6b65726e656c5f6d656d6f72795f726f6f745f7072696d697469766573_626f72726f775f616c6c6f63 : (unit) -> ((Uint63.t, (Uint63.t, Uint63.t option) Soma_effect.callback) Soma_effect.callback -> Uint63.t -> Uint63.t -> Uint63.t option) =
        fun a0 -> Fun.id

      (* native kernel_memory_root_primitives.borrow_space *)
      let soma_native_6b65726e656c5f6d656d6f72795f726f6f745f7072696d697469766573_626f72726f775f7370616365 : (unit) -> (Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t) =
        fun a0 -> Guest.space_new_ro

      (* native kernel_memory_root_primitives.borrow_table *)
      let soma_native_6b65726e656c5f6d656d6f72795f726f6f745f7072696d697469766573_626f72726f775f7461626c65 : (unit) -> ((Uint63.t, (Uint63.t, Uint63.t) Soma_effect.table) Soma_effect.callback -> Uint63.t -> (Uint63.t, Uint63.t) Soma_effect.table) =
        fun a0 -> Fun.id

      (* native kernel_memory_root_primitives.read_limit *)
      let soma_native_6b65726e656c5f6d656d6f72795f726f6f745f7072696d697469766573_726561645f6c696d6974 : (unit) -> (Uint63.t Soma_handles.reference -> Uint63.t) =
        fun a0 -> Stdlib.( ! )

      (* native kernel_memory_root_primitives.map *)
      let soma_native_6b65726e656c5f6d656d6f72795f726f6f745f7072696d697469766573_6d6170 : (unit) -> (Uint63.t -> Uint63.t -> Uint63.t -> bool) =
        fun a0 -> Guest.space_map

      (* native kernel_memory_root_primitives.copy *)
      let soma_native_6b65726e656c5f6d656d6f72795f726f6f745f7072696d697469766573_636f7079 : (unit) -> (Uint63.t -> Uint63.t -> Uint63.t -> unit) =
        fun a0 -> Guest.raw_memmove

      (* native kernel_memory_root_primitives.alloc *)
      let soma_native_6b65726e656c5f6d656d6f72795f726f6f745f7072696d697469766573_616c6c6f63 : ((Soma_callable_db080de088886896276375f6d21e89a81d1dda45af1d2c09ccb37d2dd7b5cae2.t) * ((Uint63.t option) * (Uint63.t))) -> (Uint63.t option) =
        fun (a0, (a1, a2)) -> a0 ?align:a1 a2

      (* native kernel_memory_root_primitives.clear *)
      let soma_native_6b65726e656c5f6d656d6f72795f726f6f745f7072696d697469766573_636c656172 : (unit) -> (Uint63.t -> Uint63.t -> Uint63.t -> unit) =
        fun a0 -> Guest.raw_memset

      (* native kernel_memory_root_primitives.unmap *)
      let soma_native_6b65726e656c5f6d656d6f72795f726f6f745f7072696d697469766573_756e6d6170 : (unit) -> (Uint63.t -> Uint63.t -> unit) =
        fun a0 -> Guest.space_unmap

      (* native kernel_memory_root_primitives.make_memory *)
      let soma_native_6b65726e656c5f6d656d6f72795f726f6f745f7072696d697469766573_6d616b655f6d656d6f7279 : (unit) -> ((Uint63.t -> Uint63.t -> Uint63.t option) -> (unit -> Uint63.t option) -> Soma_handles.exception_value -> (Uint63.t -> Uint63.t -> Uint63.t -> unit) -> (Uint63.t -> Uint63.t -> Uint63.t -> unit) -> (Uint63.t -> Uint63.t -> Uint63.t -> bool) -> (Uint63.t -> Uint63.t -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm) Kernel_memory.effects) =
        fun a0 -> Kernel_memory_provider.operations

      (* native kernel_memory_root_primitives.low_base *)
      let soma_native_6b65726e656c5f6d656d6f72795f726f6f745f7072696d697469766573_6c6f775f62617365 : (unit) -> (Uint63.t) =
        fun a0 -> Mem.lo

      (* native kernel_memory_root_primitives.release_for *)
      let soma_native_6b65726e656c5f6d656d6f72795f726f6f745f7072696d697469766573_72656c656173655f666f72 : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm) Kernel_memory.effects -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm -> Uint63.t -> Uint63.t -> Uint63.t -> unit) =
        fun a0 -> Kernel_memory.release_for

      (* native kernel_memory_root_primitives.low_limit *)
      let soma_native_6b65726e656c5f6d656d6f72795f726f6f745f7072696d697469766573_6c6f775f6c696d6974 : (unit) -> (Uint63.t Soma_handles.reference) =
        fun a0 -> Mem.hi

      (* native kernel_memory_root_primitives.allocator *)
      let soma_native_6b65726e656c5f6d656d6f72795f726f6f745f7072696d697469766573_616c6c6f6361746f72 : (unit) -> (Soma_callable_db080de088886896276375f6d21e89a81d1dda45af1d2c09ccb37d2dd7b5cae2.t) =
        fun a0 -> Mem.alloc

      (* native kernel_memory_root_primitives.guest_fault *)
      let soma_native_6b65726e656c5f6d656d6f72795f726f6f745f7072696d697469766573_67756573745f6661756c74 : (unit) -> (Soma_handles.exception_value) =
        fun a0 -> Guest.Fault

      (* native kernel_memory_root_primitives.guest_high *)
      let soma_native_6b65726e656c5f6d656d6f72795f726f6f745f7072696d697469766573_67756573745f68696768 : (unit) -> (Uint63.t) =
        fun a0 -> Guest.high_base

      (* native kernel_memory_root_primitives.label_child *)
      let soma_native_6b65726e656c5f6d656d6f72795f726f6f745f7072696d697469766573_6c6162656c5f6368696c64 : (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> bool) -> (Soma_callable_22b752cd65b985ae42baf483757655d02945bbb2432fcf7c060e7d8eefe31454.t) =
        fun a0 -> (fun ~parent:value0 value1 -> a0 value0 value1)

      (* native kernel_memory_root_primitives.expand_space *)
      let soma_native_6b65726e656c5f6d656d6f72795f726f6f745f7072696d697469766573_657870616e645f7370616365 : (unit) -> (Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t) =
        fun a0 -> Guest.space_new

      (* native kernel_memory_root_primitives.ensure *)
      let soma_native_6b65726e656c5f6d656d6f72795f726f6f745f7072696d697469766573_656e73757265 : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, ((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state, Guest.space) Kernel_high_init.operations -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm) =
        fun a0 -> Kernel_high_init.run_ensure

      (* native kernel_memory_root_primitives.make_child *)
      let soma_native_6b65726e656c5f6d656d6f72795f726f6f745f7072696d697469766573_6d616b655f6368696c64 : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, ((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state, Guest.space) Kernel_high_init.operations -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> bool) =
        fun a0 -> Kernel_high_init.run_cow_child

      (* native kernel_mapping_provider_primitives.read_high *)
      let soma_native_6b65726e656c5f6d617070696e675f70726f76696465725f7072696d697469766573_726561645f68696768 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm -> ((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state) =
        fun a0 -> (fun (record : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm) -> record.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.high_state)

      (* native kernel_mapping_provider_primitives.write_reserved *)
      let soma_native_6b65726e656c5f6d617070696e675f70726f76696465725f7072696d697469766573_77726974655f7265736572766564 : (unit) -> (((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state -> (Uint63.t * Uint63.t) list -> ((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state) =
        fun a0 -> Kernel_memory.space_with_resv

      (* native kernel_mapping_provider_primitives.brk_high *)
      let soma_native_6b65726e656c5f6d617070696e675f70726f76696465725f7072696d697469766573_62726b5f68696768 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Uint63.t) =
        fun a0 -> Kernel_process.read_brk_hi

      (* native kernel_mapping_provider_primitives.shared_store *)
      let soma_native_6b65726e656c5f6d617070696e675f70726f76696465725f7072696d697469766573_7368617265645f73746f7265 : (unit) -> ((Uint63.t, (Uint63.t * Uint63.t * Uint63.t) list) Soma_effect.table -> Uint63.t -> (Uint63.t * Uint63.t * Uint63.t) list -> unit) =
        fun a0 -> Hashtbl.replace

      (* native kernel_mapping_provider_primitives.store_process *)
      let soma_native_6b65726e656c5f6d617070696e675f70726f76696465725f7072696d697469766573_73746f72655f70726f63657373 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> unit) =
        fun a0 -> (fun (record : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) value -> record.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.process_state <- value)

      (* native kernel_mapping_provider_primitives.read_trace *)
      let soma_native_6b65726e656c5f6d617070696e675f70726f76696465725f7072696d697469766573_726561645f7472616365 : (unit) -> (bool Soma_handles.reference -> bool) =
        fun a0 -> Stdlib.( ! )

      (* native kernel_mapping_provider_primitives.object_kind *)
      let soma_native_6b65726e656c5f6d617070696e675f70726f76696465725f7072696d697469766573_6f626a6563745f6b696e64 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind) =
        fun a0 -> (fun (record : Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj) -> record.Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.k)

      (* native kernel_mapping_provider_primitives.build_state *)
      let soma_native_6b65726e656c5f6d617070696e675f70726f76696465725f7072696d697469766573_6275696c645f7374617465 : (unit) -> ((Uint63.t * Uint63.t) list -> (Uint63.t * Uint63.t) list -> Uint63.t -> Uint63.t -> Uint63.t -> bool -> Kernel_mapping.mapping_state) =
        fun a0 -> (fun p0 p1 p2 p3 p4 p5 -> ({ Kernel_mapping.map_ranges = p0; Kernel_mapping.file_ranges = p1; Kernel_mapping.break_lower = p2; Kernel_mapping.break_current = p3; Kernel_mapping.break_upper = p4; Kernel_mapping.has_high = p5 } : Kernel_mapping.mapping_state))

      (* native kernel_mapping_provider_primitives.store_high *)
      let soma_native_6b65726e656c5f6d617070696e675f70726f76696465725f7072696d697469766573_73746f72655f68696768 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm -> ((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state -> unit) =
        fun a0 -> (fun (record : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm) value -> record.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.high_state <- value)

      (* native kernel_mapping_provider_primitives.object_of_fd *)
      let soma_native_6b65726e656c5f6d617070696e675f70726f76696465725f7072696d697469766573_6f626a6563745f6f665f6664 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.fd -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj) =
        fun a0 -> (fun (record : Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.fd) -> record.Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj)

      (* native kernel_mapping_provider_primitives.read_process *)
      let soma_native_6b65726e656c5f6d617070696e675f70726f76696465725f7072696d697469766573_726561645f70726f63657373 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> (fun (record : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) -> record.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.process_state)

      (* native kernel_mapping_provider_primitives.brk *)
      let soma_native_6b65726e656c5f6d617070696e675f70726f76696465725f7072696d697469766573_62726b : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Uint63.t) =
        fun a0 -> Kernel_process.read_brk

      (* native kernel_mapping_provider_primitives.log *)
      let soma_native_6b65726e656c5f6d617070696e675f70726f76696465725f7072696d697469766573_6c6f67 : (unit) -> (bool -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> Uint63.t -> unit) -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> Uint63.t -> unit) =
        fun a0 -> Kernel_small.native_high_log

      (* native kernel_mapping_provider_primitives.high *)
      let soma_native_6b65726e656c5f6d617070696e675f70726f76696465725f7072696d697469766573_68696768 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm option) =
        fun a0 -> Kernel_process.read_high_memory

      (* native kernel_mapping_provider_primitives.maps *)
      let soma_native_6b65726e656c5f6d617070696e675f70726f76696465725f7072696d697469766573_6d617073 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> (Uint63.t * Uint63.t) list) =
        fun a0 -> Kernel_process.read_maps

      (* native kernel_mapping_provider_primitives.root *)
      let soma_native_6b65726e656c5f6d617070696e675f70726f76696465725f7072696d697469766573_726f6f74 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Uint63.t) =
        fun a0 -> Kernel_process.read_space

      (* native kernel_mapping_provider_primitives.build *)
      let soma_native_6b65726e656c5f6d617070696e675f70726f76696465725f7072696d697469766573_6275696c64 : (unit) -> ((Uint63.t -> Uint63.t -> bool) -> (Uint63.t -> Uint63.t -> bool) -> (Uint63.t -> Uint63.t option) -> (Uint63.t -> Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node option) -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node -> Uint63.t -> Uint63.t -> Uint63.t option) -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node -> Uint63.t -> Uint63.t -> Uint63.t -> unit) -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t Soma_handles.promise) -> (Uint63.t -> Uint63.t -> unit) -> (Uint63.t -> Uint63.t -> unit) -> (Uint63.t -> Uint63.t -> unit) -> (unit -> (Uint63.t * (Uint63.t * Uint63.t) list)) -> (Uint63.t -> Uint63.t -> unit) -> (Uint63.t -> Uint63.t -> unit) -> (Uint63.t -> Uint63.t -> unit) -> (Uint63.t -> unit) -> (Uint63.t -> Uint63.t -> unit) -> (Uint63.t -> unit) -> (Uint63.t -> unit) -> (Uint63.t -> Uint63.t -> Uint63.t -> unit) -> (Uint63.t -> Uint63.t -> Uint63.t -> unit) -> (unit -> unit) -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node) Kernel_mapping.effects) =
        fun a0 -> Kernel_mapping.build_effects

      (* native kernel_mapping_provider_primitives.fmaps *)
      let soma_native_6b65726e656c5f6d617070696e675f70726f76696465725f7072696d697469766573_666d617073 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> (Uint63.t * Uint63.t) list) =
        fun a0 -> Kernel_process.read_fmaps

      (* native kernel_mapping_provider_primitives.inode *)
      let soma_native_6b65726e656c5f6d617070696e675f70726f76696465725f7072696d697469766573_696e6f6465 : (unit) -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node -> Uint63.t) =
        fun a0 -> (fun (record : Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node) -> record.Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.ino)

      (* native kernel_mapping_provider_primitives.pread *)
      let soma_native_6b65726e656c5f6d617070696e675f70726f76696465725f7072696d697469766573_7072656164 : (unit) -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t Soma_handles.promise) =
        fun a0 -> Vfs.pread_guest

      (* native kernel_mapping_provider_primitives.write_brk *)
      let soma_native_6b65726e656c5f6d617070696e675f70726f76696465725f7072696d697469766573_77726974655f62726b : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Uint63.t -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> Kernel_process.with_brk

      (* native kernel_mapping_provider_primitives.write_brk_high *)
      let soma_native_6b65726e656c5f6d617070696e675f70726f76696465725f7072696d697469766573_77726974655f62726b5f68696768 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Uint63.t -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> Kernel_process.with_brk_hi

      (* native kernel_mapping_provider_primitives.record_shared *)
      let soma_native_6b65726e656c5f6d617070696e675f70726f76696465725f7072696d697469766573_7265636f72645f736861726564 : (unit) -> ((Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node -> (Uint63.t * Uint63.t * Uint63.t) list option) -> (Uint63.t -> Uint63.t -> Uint63.t -> (Uint63.t * Uint63.t * Uint63.t)) -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node -> (Uint63.t * Uint63.t * Uint63.t) list -> unit) -> Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node -> Uint63.t -> Uint63.t -> Uint63.t -> unit) =
        fun a0 -> Kernel_small.record

      (* native kernel_mapping_provider_primitives.write_fmaps *)
      let soma_native_6b65726e656c5f6d617070696e675f70726f76696465725f7072696d697469766573_77726974655f666d617073 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> (Uint63.t * Uint63.t) list -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> Kernel_process.with_fmaps

      (* native kernel_mapping_provider_primitives.high_next *)
      let soma_native_6b65726e656c5f6d617070696e675f70726f76696465725f7072696d697469766573_686967685f6e657874 : (unit) -> (((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state -> Uint63.t) =
        fun a0 -> Kernel_memory.next_address

      (* native kernel_mapping_provider_primitives.regular_node *)
      let soma_native_6b65726e656c5f6d617070696e675f70726f76696465725f7072696d697469766573_726567756c61725f6e6f6465 : (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind) -> (Vfs.node option) =
        fun a0 -> match a0 with Kernel_objects.Layout.Reg p0 -> Some (p0) | _ -> None

      (* native kernel_mapping_provider_primitives.shared_entries *)
      let soma_native_6b65726e656c5f6d617070696e675f70726f76696465725f7072696d697469766573_7368617265645f656e7472696573 : (unit) -> ((Uint63.t, (Uint63.t * Uint63.t * Uint63.t) list) Soma_effect.table -> Uint63.t -> (Uint63.t * Uint63.t * Uint63.t) list option) =
        fun a0 -> Hashtbl.find_opt

      (* native kernel_mapping_provider_primitives.reservations *)
      let soma_native_6b65726e656c5f6d617070696e675f70726f76696465725f7072696d697469766573_7265736572766174696f6e73 : (unit) -> (((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state -> (Uint63.t * Uint63.t) list) =
        fun a0 -> Kernel_memory.reservations

      (* native kernel_mapping_provider_primitives.raw_descriptor *)
      let soma_native_6b65726e656c5f6d617070696e675f70726f76696465725f7072696d697469766573_7261775f64657363726970746f72 : (unit) -> (Kernel_objects.Layout.fd -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.fd) =
        fun a0 -> Fun.id

      (* native kernel_mapping_provider_primitives.raw_node *)
      let soma_native_6b65726e656c5f6d617070696e675f70726f76696465725f7072696d697469766573_7261775f6e6f6465 : (unit) -> (Vfs.node -> Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node) =
        fun a0 -> Fun.id

      (* native kernel_mapping_provider_primitives.write_next *)
      let soma_native_6b65726e656c5f6d617070696e675f70726f76696465725f7072696d697469766573_77726974655f6e657874 : (unit) -> (((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state -> Uint63.t -> ((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state) =
        fun a0 -> Kernel_memory.space_with_next_va

      (* native kernel_mapping_provider_primitives.brk_low *)
      let soma_native_6b65726e656c5f6d617070696e675f70726f76696465725f7072696d697469766573_62726b5f6c6f77 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Uint63.t) =
        fun a0 -> Kernel_process.read_brk_lo

      (* native kernel_mapping_provider_primitives.borrow_case *)
      let soma_native_6b65726e656c5f6d617070696e675f70726f76696465725f7072696d697469766573_626f72726f775f63617365 : (unit) -> ((Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, Vfs.node option) Soma_effect.callback -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind -> Vfs.node option) =
        fun a0 -> Fun.id

      (* native kernel_image_provider_primitives.insert *)
      let soma_native_6b65726e656c5f696d6167655f70726f76696465725f7072696d697469766573_696e73657274 : (unit) -> ((Uint63.t, Soma_algebraic_6b0f11d99f5b8d368f1bad6dea0ace4b4d5f03dafc65100a84e5e0ebbb3069e7.fimg) Soma_effect.table -> Uint63.t -> Soma_algebraic_6b0f11d99f5b8d368f1bad6dea0ace4b4d5f03dafc65100a84e5e0ebbb3069e7.fimg -> unit) =
        fun a0 -> Hashtbl.replace

      (* native kernel_image_provider_primitives.remove *)
      let soma_native_6b65726e656c5f696d6167655f70726f76696465725f7072696d697469766573_72656d6f7665 : (unit) -> ((Uint63.t, Soma_algebraic_6b0f11d99f5b8d368f1bad6dea0ace4b4d5f03dafc65100a84e5e0ebbb3069e7.fimg) Soma_effect.table -> Uint63.t -> unit) =
        fun a0 -> Hashtbl.remove

      (* native kernel_image_provider_primitives.shared *)
      let soma_native_6b65726e656c5f696d6167655f70726f76696465725f7072696d697469766573_736861726564 : (Guest.space option) -> (Soma_variant_c91be53eef1c98edc9a079d191cbf668c082f838d91317d751f22da5f4cf2bb0.t) =
        fun a0 -> `Shared a0

      (* native kernel_image_provider_primitives.make_image *)
      let soma_native_6b65726e656c5f696d6167655f70726f76696465725f7072696d697469766573_6d616b655f696d616765 : (unit) -> ((Uint63.t * Uint63.t) -> (Uint63.t * Uint63.t * bool) list -> Uint63.t -> Soma_algebraic_6b0f11d99f5b8d368f1bad6dea0ace4b4d5f03dafc65100a84e5e0ebbb3069e7.fimg) =
        fun a0 -> (fun p0 p1 p2 -> ({ Soma_algebraic_6b0f11d99f5b8d368f1bad6dea0ace4b4d5f03dafc65100a84e5e0ebbb3069e7.span = p0; Soma_algebraic_6b0f11d99f5b8d368f1bad6dea0ace4b4d5f03dafc65100a84e5e0ebbb3069e7.segs = p1; Soma_algebraic_6b0f11d99f5b8d368f1bad6dea0ace4b4d5f03dafc65100a84e5e0ebbb3069e7.refs = p2 } : Soma_algebraic_6b0f11d99f5b8d368f1bad6dea0ace4b4d5f03dafc65100a84e5e0ebbb3069e7.fimg))

      (* native kernel_image_provider_primitives.resolve_claim *)
      let soma_native_6b65726e656c5f696d6167655f70726f76696465725f7072696d697469766573_7265736f6c76655f636c61696d : (unit) -> ((unit -> Soma_variant_c91be53eef1c98edc9a079d191cbf668c082f838d91317d751f22da5f4cf2bb0.t) -> (Guest.space option -> Soma_variant_c91be53eef1c98edc9a079d191cbf668c082f838d91317d751f22da5f4cf2bb0.t) -> (Guest.space option -> Soma_variant_c91be53eef1c98edc9a079d191cbf668c082f838d91317d751f22da5f4cf2bb0.t) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Guest.space option) -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Kernel_image.image_result -> Soma_variant_c91be53eef1c98edc9a079d191cbf668c082f838d91317d751f22da5f4cf2bb0.t) =
        fun a0 -> Kernel_image.resolve_claim

      (* native kernel_image_provider_primitives.set_refs *)
      let soma_native_6b65726e656c5f696d6167655f70726f76696465725f7072696d697469766573_7365745f72656673 : (unit) -> (Soma_algebraic_6b0f11d99f5b8d368f1bad6dea0ace4b4d5f03dafc65100a84e5e0ebbb3069e7.fimg -> Uint63.t -> unit) =
        fun a0 -> (fun (record : Soma_algebraic_6b0f11d99f5b8d368f1bad6dea0ace4b4d5f03dafc65100a84e5e0ebbb3069e7.fimg) value -> record.Soma_algebraic_6b0f11d99f5b8d368f1bad6dea0ace4b4d5f03dafc65100a84e5e0ebbb3069e7.refs <- value)

      (* native kernel_image_provider_primitives.window_alias *)
      let soma_native_6b65726e656c5f696d6167655f70726f76696465725f7072696d697469766573_77696e646f775f616c696173 : (unit) -> (Soma_algebraic_84d1dd4ba5ee8292b9a8835aa4dfe72edf958d496ee4f9224f69761a980ff162.space -> Guest.space) =
        fun a0 -> Fun.id

      (* native kernel_image_provider_primitives.get_high *)
      let soma_native_6b65726e656c5f696d6167655f70726f76696465725f7072696d697469766573_6765745f68696768 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm option) =
        fun a0 -> Kernel_process.read_high_memory

      (* native kernel_image_provider_primitives.get_maps *)
      let soma_native_6b65726e656c5f696d6167655f70726f76696465725f7072696d697469766573_6765745f6d617073 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> (Uint63.t * Uint63.t) list) =
        fun a0 -> Kernel_process.read_maps

      (* native kernel_image_provider_primitives.high_chunks *)
      let soma_native_6b65726e656c5f696d6167655f70726f76696465725f7072696d697469766573_686967685f6368756e6b73 : (unit) -> (((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state -> (Uint63.t * Uint63.t) list) =
        fun a0 -> Kernel_memory.registered_chunks

      (* native kernel_image_provider_primitives.proc_read *)
      let soma_native_6b65726e656c5f696d6167655f70726f76696465725f7072696d697469766573_70726f635f72656164 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> (fun (record : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) -> record.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.process_state)

      (* native kernel_image_provider_primitives.get_fixed *)
      let soma_native_6b65726e656c5f696d6167655f70726f76696465725f7072696d697469766573_6765745f6669786564 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Uint63.t list) =
        fun a0 -> Kernel_process.read_fixed

      (* native kernel_image_provider_primitives.borrow_result *)
      let soma_native_6b65726e656c5f696d6167655f70726f76696465725f7072696d697469766573_626f72726f775f726573756c74 : (unit) -> ((Guest.space option, Soma_variant_c91be53eef1c98edc9a079d191cbf668c082f838d91317d751f22da5f4cf2bb0.t) Soma_effect.callback -> Guest.space option -> Soma_variant_c91be53eef1c98edc9a079d191cbf668c082f838d91317d751f22da5f4cf2bb0.t) =
        fun a0 -> Fun.id

      (* native kernel_image_provider_primitives.make_view *)
      let soma_native_6b65726e656c5f696d6167655f70726f76696465725f7072696d697469766573_6d616b655f76696577 : (unit) -> (Uint63.t -> Uint63.t -> ((Uint63.t * Uint63.t) * bool) list -> Uint63.t -> Kernel_image.image_state) =
        fun a0 -> (fun p0 p1 p2 p3 -> ({ Kernel_image.image_low = p0; Kernel_image.image_high = p1; Kernel_image.image_segments = p2; Kernel_image.image_refs = p3 } : Kernel_image.image_state))

      (* native kernel_image_provider_primitives.get_pid *)
      let soma_native_6b65726e656c5f696d6167655f70726f76696465725f7072696d697469766573_6765745f706964 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Uint63.t) =
        fun a0 -> Kernel_process.read_pid

      (* native kernel_image_provider_primitives.get_window *)
      let soma_native_6b65726e656c5f696d6167655f70726f76696465725f7072696d697469766573_6765745f77696e646f77 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Guest.space option) =
        fun a0 -> Kernel_process.read_guest_window

      (* native kernel_image_provider_primitives.with_fixed *)
      let soma_native_6b65726e656c5f696d6167655f70726f76696465725f7072696d697469766573_776974685f6669786564 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Uint63.t list -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> Kernel_process.with_fixed

      (* native kernel_image_provider_primitives.with_owned *)
      let soma_native_6b65726e656c5f696d6167655f70726f76696465725f7072696d697469766573_776974685f6f776e6564 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> ((Uint63.t * Uint63.t) * Uint63.t) option -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> Kernel_process.with_owned_space

      (* native kernel_image_provider_primitives.with_space *)
      let soma_native_6b65726e656c5f696d6167655f70726f76696465725f7072696d697469766573_776974685f7370616365 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Uint63.t -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> Kernel_process.with_space

      (* native kernel_image_provider_primitives.leave_process *)
      let soma_native_6b65726e656c5f696d6167655f70726f76696465725f7072696d697469766573_6c656176655f70726f63657373 : (unit) -> (Kernel_image.memory_operations -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Soma_algebraic_6b0f11d99f5b8d368f1bad6dea0ace4b4d5f03dafc65100a84e5e0ebbb3069e7.fimg) Kernel_image.effects) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t list) -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> unit) =
        fun a0 -> Kernel_image.leave_process

      (* native kernel_image_provider_primitives.image_refs *)
      let soma_native_6b65726e656c5f696d6167655f70726f76696465725f7072696d697469766573_696d6167655f72656673 : (unit) -> (Soma_algebraic_6b0f11d99f5b8d368f1bad6dea0ace4b4d5f03dafc65100a84e5e0ebbb3069e7.fimg -> Uint63.t) =
        fun a0 -> (fun (record : Soma_algebraic_6b0f11d99f5b8d368f1bad6dea0ace4b4d5f03dafc65100a84e5e0ebbb3069e7.fimg) -> record.Soma_algebraic_6b0f11d99f5b8d368f1bad6dea0ace4b4d5f03dafc65100a84e5e0ebbb3069e7.refs)

      (* native kernel_image_provider_primitives.image_span *)
      let soma_native_6b65726e656c5f696d6167655f70726f76696465725f7072696d697469766573_696d6167655f7370616e : (unit) -> (Soma_algebraic_6b0f11d99f5b8d368f1bad6dea0ace4b4d5f03dafc65100a84e5e0ebbb3069e7.fimg -> (Uint63.t * Uint63.t)) =
        fun a0 -> (fun (record : Soma_algebraic_6b0f11d99f5b8d368f1bad6dea0ace4b4d5f03dafc65100a84e5e0ebbb3069e7.fimg) -> record.Soma_algebraic_6b0f11d99f5b8d368f1bad6dea0ace4b4d5f03dafc65100a84e5e0ebbb3069e7.span)

      (* native kernel_image_provider_primitives.iterate *)
      let soma_native_6b65726e656c5f696d6167655f70726f76696465725f7072696d697469766573_69746572617465 : (unit) -> (((Uint63.t * Uint63.t) -> unit) -> (Uint63.t * Uint63.t) list -> unit) =
        fun a0 -> List.iter

      (* native kernel_image_provider_primitives.map_segments *)
      let soma_native_6b65726e656c5f696d6167655f70726f76696465725f7072696d697469766573_6d61705f7365676d656e7473 : (unit) -> (((Uint63.t * Uint63.t * bool) -> ((Uint63.t * Uint63.t) * bool)) -> (Uint63.t * Uint63.t * bool) list -> ((Uint63.t * Uint63.t) * bool) list) =
        fun a0 -> List.map

      (* native kernel_image_provider_primitives.owned_span *)
      let soma_native_6b65726e656c5f696d6167655f70726f76696465725f7072696d697469766573_6f776e65645f7370616e : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> ((Uint63.t * Uint63.t) * Uint63.t) option) =
        fun a0 -> Kernel_process.read_owned_span

      (* native kernel_image_provider_primitives.with_high *)
      let soma_native_6b65726e656c5f696d6167655f70726f76696465725f7072696d697469766573_776974685f68696768 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm option -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> Kernel_process.with_hvm

      (* native kernel_image_provider_primitives.with_maps *)
      let soma_native_6b65726e656c5f696d6167655f70726f76696465725f7072696d697469766573_776974685f6d617073 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> (Uint63.t * Uint63.t) list -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> Kernel_process.with_maps

      (* native kernel_image_provider_primitives.find *)
      let soma_native_6b65726e656c5f696d6167655f70726f76696465725f7072696d697469766573_66696e64 : (unit) -> ((Uint63.t, Soma_algebraic_6b0f11d99f5b8d368f1bad6dea0ace4b4d5f03dafc65100a84e5e0ebbb3069e7.fimg) Soma_effect.table -> Uint63.t -> Soma_algebraic_6b0f11d99f5b8d368f1bad6dea0ace4b4d5f03dafc65100a84e5e0ebbb3069e7.fimg option) =
        fun a0 -> Hashtbl.find_opt

      (* native kernel_image_provider_primitives.fold *)
      let soma_native_6b65726e656c5f696d6167655f70726f76696465725f7072696d697469766573_666f6c64 : (unit) -> ((Uint63.t -> Soma_algebraic_6b0f11d99f5b8d368f1bad6dea0ace4b4d5f03dafc65100a84e5e0ebbb3069e7.fimg -> (Uint63.t * Uint63.t) list -> (Uint63.t * Uint63.t) list) -> (Uint63.t, Soma_algebraic_6b0f11d99f5b8d368f1bad6dea0ace4b4d5f03dafc65100a84e5e0ebbb3069e7.fimg) Soma_effect.table -> (Uint63.t * Uint63.t) list -> (Uint63.t * Uint63.t) list) =
        fun a0 -> Hashtbl.fold

      (* native kernel_image_provider_primitives.guest_window *)
      let soma_native_6b65726e656c5f696d6167655f70726f76696465725f7072696d697469766573_67756573745f77696e646f77 : (unit) -> (Uint63.t -> Uint63.t -> Uint63.t -> (Uint63.t -> Uint63.t) -> Uint63.t -> Uint63.t -> Soma_algebraic_84d1dd4ba5ee8292b9a8835aa4dfe72edf958d496ee4f9224f69761a980ff162.space) =
        fun a0 -> (fun p0 p1 p2 p3 p4 p5 -> ({ Soma_algebraic_84d1dd4ba5ee8292b9a8835aa4dfe72edf958d496ee4f9224f69761a980ff162.lo = p0; Soma_algebraic_84d1dd4ba5ee8292b9a8835aa4dfe72edf958d496ee4f9224f69761a980ff162.hi = p1; Soma_algebraic_84d1dd4ba5ee8292b9a8835aa4dfe72edf958d496ee4f9224f69761a980ff162.delta = p2; Soma_algebraic_84d1dd4ba5ee8292b9a8835aa4dfe72edf958d496ee4f9224f69761a980ff162.page = p3; Soma_algebraic_84d1dd4ba5ee8292b9a8835aa4dfe72edf958d496ee4f9224f69761a980ff162.cow_lo = p4; Soma_algebraic_84d1dd4ba5ee8292b9a8835aa4dfe72edf958d496ee4f9224f69761a980ff162.cow_hi = p5 } : Soma_algebraic_84d1dd4ba5ee8292b9a8835aa4dfe72edf958d496ee4f9224f69761a980ff162.space))

      (* native kernel_image_provider_primitives.build *)
      let soma_native_6b65726e656c5f696d6167655f70726f76696465725f7072696d697469766573_6275696c64 : (unit) -> ((Uint63.t -> Soma_algebraic_6b0f11d99f5b8d368f1bad6dea0ace4b4d5f03dafc65100a84e5e0ebbb3069e7.fimg option) -> (Soma_algebraic_6b0f11d99f5b8d368f1bad6dea0ace4b4d5f03dafc65100a84e5e0ebbb3069e7.fimg -> Kernel_image.image_state) -> (unit -> (Uint63.t * Uint63.t) list) -> (Uint63.t -> Uint63.t -> bool) -> (Uint63.t -> Uint63.t option) -> (Uint63.t -> Uint63.t -> unit) -> (Uint63.t -> Uint63.t -> bool) -> (Uint63.t -> Uint63.t -> (Uint63.t * Uint63.t) list) -> (Soma_algebraic_6b0f11d99f5b8d368f1bad6dea0ace4b4d5f03dafc65100a84e5e0ebbb3069e7.fimg -> Uint63.t -> unit) -> (Uint63.t -> unit) -> (Uint63.t -> Uint63.t -> Uint63.t -> (Uint63.t * Uint63.t * bool) list -> unit) -> (Uint63.t -> unit) -> (unit -> unit) -> ((Uint63.t * Uint63.t) list -> unit) -> (unit -> unit) -> (Uint63.t -> unit) -> (Uint63.t -> Uint63.t -> Uint63.t -> unit) -> (unit -> unit) -> (Uint63.t -> Uint63.t -> Uint63.t -> unit) -> (unit -> unit) -> (unit -> unit) -> (Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> unit) -> (Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> unit) -> (Soma_algebraic_6b0f11d99f5b8d368f1bad6dea0ace4b4d5f03dafc65100a84e5e0ebbb3069e7.fimg) Kernel_image.effects) =
        fun a0 -> Kernel_image.make_effects

      (* native kernel_image_provider_primitives.fresh *)
      let soma_native_6b65726e656c5f696d6167655f70726f76696465725f7072696d697469766573_6672657368 : (unit) -> (Soma_variant_c91be53eef1c98edc9a079d191cbf668c082f838d91317d751f22da5f4cf2bb0.t) =
        fun a0 -> `Fresh

      (* native kernel_image_provider_primitives.drop_process *)
      let soma_native_6b65726e656c5f696d6167655f70726f76696465725f7072696d697469766573_64726f705f70726f63657373 : (unit) -> (Kernel_image.memory_operations -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Soma_algebraic_6b0f11d99f5b8d368f1bad6dea0ace4b4d5f03dafc65100a84e5e0ebbb3069e7.fimg) Kernel_image.effects) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Uint63.t * ((Uint63.t * (Uint63.t * Uint63.t) list) option * ((Uint63.t * Uint63.t) * Uint63.t) option))) -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> unit) =
        fun a0 -> Kernel_image.drop_process

      (* native kernel_image_provider_primitives.flatten_segments *)
      let soma_native_6b65726e656c5f696d6167655f70726f76696465725f7072696d697469766573_666c617474656e5f7365676d656e7473 : (unit) -> ((((Uint63.t * Uint63.t * bool) -> ((Uint63.t * Uint63.t) * bool)) -> (Uint63.t * Uint63.t * bool) list -> ((Uint63.t * Uint63.t) * bool) list) -> (Uint63.t * Uint63.t * bool) list -> ((Uint63.t * Uint63.t) * bool) list) =
        fun a0 -> Kernel_image.flatten_segments

      (* native kernel_image_provider_primitives.release_process *)
      let soma_native_6b65726e656c5f696d6167655f70726f76696465725f7072696d697469766573_72656c656173655f70726f63657373 : (unit) -> (Kernel_image.memory_operations -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Soma_algebraic_6b0f11d99f5b8d368f1bad6dea0ace4b4d5f03dafc65100a84e5e0ebbb3069e7.fimg) Kernel_image.effects) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Uint63.t * Uint63.t) list) -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> unit) =
        fun a0 -> Kernel_image.release_process

      (* native kernel_image_provider_primitives.high_owner *)
      let soma_native_6b65726e656c5f696d6167655f70726f76696465725f7072696d697469766573_686967685f6f776e6572 : (unit) -> (((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state -> Uint63.t) =
        fun a0 -> Kernel_memory.registered_owner

      (* native kernel_image_provider_primitives.proc_write *)
      let soma_native_6b65726e656c5f696d6167655f70726f76696465725f7072696d697469766573_70726f635f7772697465 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> unit) =
        fun a0 -> (fun (record : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) value -> record.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.process_state <- value)

      (* native kernel_image_provider_primitives.with_window *)
      let soma_native_6b65726e656c5f696d6167655f70726f76696465725f7072696d697469766573_776974685f77696e646f77 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Guest.space option -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> Kernel_process.with_gspace

      (* native kernel_image_provider_primitives.high_read *)
      let soma_native_6b65726e656c5f696d6167655f70726f76696465725f7072696d697469766573_686967685f72656164 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm -> ((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state) =
        fun a0 -> (fun (record : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm) -> record.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.high_state)

      (* native kernel_image_provider_primitives.image_segments *)
      let soma_native_6b65726e656c5f696d6167655f70726f76696465725f7072696d697469766573_696d6167655f7365676d656e7473 : (unit) -> (Soma_algebraic_6b0f11d99f5b8d368f1bad6dea0ace4b4d5f03dafc65100a84e5e0ebbb3069e7.fimg -> (Uint63.t * Uint63.t * bool) list) =
        fun a0 -> (fun (record : Soma_algebraic_6b0f11d99f5b8d368f1bad6dea0ace4b4d5f03dafc65100a84e5e0ebbb3069e7.fimg) -> record.Soma_algebraic_6b0f11d99f5b8d368f1bad6dea0ace4b4d5f03dafc65100a84e5e0ebbb3069e7.segs)

      (* native kernel_image_provider_primitives.private_image *)
      let soma_native_6b65726e656c5f696d6167655f70726f76696465725f7072696d697469766573_707269766174655f696d616765 : (Guest.space option) -> (Soma_variant_c91be53eef1c98edc9a079d191cbf668c082f838d91317d751f22da5f4cf2bb0.t) =
        fun a0 -> `Private a0

      (* native kernel_image_provider_primitives.label_claim *)
      let soma_native_6b65726e656c5f696d6167655f70726f76696465725f7072696d697469766573_6c6162656c5f636c61696d : (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> (Uint63.t * Uint63.t * bool) list -> Soma_variant_c91be53eef1c98edc9a079d191cbf668c082f838d91317d751f22da5f4cf2bb0.t) -> (Soma_callable_abc636557e43cd292da527b58dd5a97466230dc23e20b6e408d2bd6eb387577e.t) =
        fun a0 -> (fun value0 ~ino:value1 value2 -> a0 value0 value1 value2)

      (* native kernel_image_provider_primitives.claim_process *)
      let soma_native_6b65726e656c5f696d6167655f70726f76696465725f7072696d697469766573_636c61696d5f70726f63657373 : (unit) -> (Kernel_image.memory_operations -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Soma_algebraic_6b0f11d99f5b8d368f1bad6dea0ace4b4d5f03dafc65100a84e5e0ebbb3069e7.fimg) Kernel_image.effects) -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> ((Uint63.t * Uint63.t) * bool) list -> Kernel_image.image_result) =
        fun a0 -> Kernel_image.claim_process

      (* native kernel_image_mapping_root_primitives.image_memory *)
      let soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_696d6167655f6d656d6f7279 : (unit) -> (Kernel_image.memory_operations) =
        fun a0 -> image_memory

      (* native kernel_image_mapping_root_primitives.missing_mapping *)
      let soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_6d697373696e675f6d617070696e67 : (unit) -> (unit -> unit -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm) =
        fun a0 -> (fun () -> fun () -> Stdlib.raise (Stdlib.Assert_failure (__FILE__, 1848, 33)))

      (* native kernel_image_mapping_root_primitives.is_free *)
      let soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_69735f66726565 : (unit) -> (Uint63.t -> Uint63.t -> bool) =
        fun a0 -> Mem.is_free

      (* native kernel_image_mapping_root_primitives.remove_range *)
      let soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_72656d6f76655f72616e6765 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> Uint63.t -> unit) =
        fun a0 -> remove_range

      (* native kernel_image_mapping_root_primitives.remove_value *)
      let soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_72656d6f76655f76616c7565 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm -> Uint63.t -> Uint63.t -> unit) =
        fun a0 -> Kernel_memory_provider.remove_reservation

      (* native kernel_image_mapping_root_primitives.private_logger *)
      let soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_707269766174655f6c6f67676572 : (unit) -> ((Soma_callable_73e6dc5ae261e01d50c8ae0686d53178913e1dc6cc4828b216bce270d3524336.t, unit) Soma_effect.callback -> unit) =
        fun a0 -> Log.info

      (* native kernel_image_mapping_root_primitives.sync *)
      let soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_73796e63 : (unit) -> (unit -> unit) =
        fun a0 -> Guest.sync_icache

      (* native kernel_image_mapping_root_primitives.private_log_entry *)
      let soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_707269766174655f6c6f675f656e747279 : (unit) -> (((Soma_callable_73e6dc5ae261e01d50c8ae0686d53178913e1dc6cc4828b216bce270d3524336.t, unit) Soma_effect.callback -> unit) -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> unit) =
        fun a0 -> Kernel_image_logging.image_private

      (* native kernel_image_mapping_root_primitives.holes *)
      let soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_686f6c6573 : (unit) -> (Uint63.t -> Uint63.t -> (Uint63.t * Uint63.t) list) =
        fun a0 -> Mem.reserve_free_in

      (* native kernel_image_mapping_root_primitives.trace *)
      let soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_7472616365 : (unit) -> (bool Soma_handles.reference) =
        fun a0 -> trace

      (* native kernel_image_mapping_root_primitives.memmove *)
      let soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_6d656d6d6f7665 : (unit) -> (Uint63.t -> Uint63.t -> Uint63.t -> unit) =
        fun a0 -> Guest.memmove

      (* native kernel_image_mapping_root_primitives.high_log_entry *)
      let soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_686967685f6c6f675f656e747279 : (unit) -> (((Soma_callable_abb9e8bd73e0049954017622d892f76dc1a597f773085f810c7b6f6d3ae84d3e.t, unit) Soma_effect.callback -> unit) -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> Uint63.t -> unit) =
        fun a0 -> Kernel_image_logging.mapping_high

      (* native kernel_image_mapping_root_primitives.image_api *)
      let soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_696d6167655f617069 : (unit) -> (Kernel_image.memory_operations -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Soma_algebraic_6b0f11d99f5b8d368f1bad6dea0ace4b4d5f03dafc65100a84e5e0ebbb3069e7.fimg) Kernel_image.effects) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t list) * ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Uint63.t * Uint63.t) list) * (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Uint63.t * ((Uint63.t * (Uint63.t * Uint63.t) list) option * ((Uint63.t * Uint63.t) * Uint63.t) option))))) -> ((Uint63.t * Uint63.t * bool) list -> ((Uint63.t * Uint63.t) * bool) list) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Kernel_image.image_result -> Soma_variant_c91be53eef1c98edc9a079d191cbf668c082f838d91317d751f22da5f4cf2bb0.t) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> unit) * ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> unit) * ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> unit) * Soma_callable_abc636557e43cd292da527b58dd5a97466230dc23e20b6e408d2bd6eb387577e.t)))) =
        fun a0 -> Kernel_image_provider.process_api

      (* native kernel_image_mapping_root_primitives.image_claim *)
      let soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_696d6167655f636c61696d : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Kernel_image.image_result -> Soma_variant_c91be53eef1c98edc9a079d191cbf668c082f838d91317d751f22da5f4cf2bb0.t) =
        fun a0 -> Kernel_image_provider.claim

      (* native kernel_image_mapping_root_primitives.image_entry *)
      let soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_696d6167655f656e747279 : (unit) -> ((Uint63.t, Soma_algebraic_6b0f11d99f5b8d368f1bad6dea0ace4b4d5f03dafc65100a84e5e0ebbb3069e7.fimg) Soma_effect.table -> (Uint63.t -> Uint63.t -> bool) -> (Uint63.t -> Uint63.t option) -> (Uint63.t -> Uint63.t -> unit) -> (Uint63.t -> Uint63.t -> bool) -> (Uint63.t -> Uint63.t -> (Uint63.t * Uint63.t) list) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> Uint63.t -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> Uint63.t) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> unit) -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Soma_algebraic_6b0f11d99f5b8d368f1bad6dea0ace4b4d5f03dafc65100a84e5e0ebbb3069e7.fimg) Kernel_image.effects) =
        fun a0 -> Kernel_image_provider.make

      (* native kernel_image_mapping_root_primitives.image_state *)
      let soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_696d6167655f7374617465 : (unit) -> (((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t list) * ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Uint63.t * Uint63.t) list) * (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Uint63.t * ((Uint63.t * (Uint63.t * Uint63.t) list) option * ((Uint63.t * Uint63.t) * Uint63.t) option)))))) =
        fun a0 -> Kernel_image_provider.state

      (* native kernel_image_mapping_root_primitives.mapping_entry *)
      let soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_6d617070696e675f656e747279 : (unit) -> ((Uint63.t, (Uint63.t * Uint63.t * Uint63.t) list) Soma_effect.table -> bool Soma_handles.reference -> (Uint63.t -> Uint63.t -> bool) -> (Uint63.t -> Uint63.t -> bool) -> (Uint63.t -> Uint63.t option) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> Kernel_objects.Layout.fd option) -> (Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t option) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> Uint63.t -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> Uint63.t -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm -> Uint63.t -> Uint63.t -> Uint63.t -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm -> Uint63.t -> Uint63.t -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> Uint63.t -> unit) -> (Uint63.t -> Uint63.t -> Uint63.t -> unit) -> (Uint63.t -> Uint63.t -> Uint63.t -> unit) -> (unit -> unit) -> (unit -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm) -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node) Kernel_mapping.effects) =
        fun a0 -> Kernel_mapping_provider.make

      (* native kernel_image_mapping_root_primitives.mapping_state *)
      let soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_6d617070696e675f7374617465 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Kernel_mapping.mapping_state) =
        fun a0 -> Kernel_mapping_provider.snapshot

      (* native kernel_image_mapping_root_primitives.inside_value *)
      let soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_696e736964655f76616c7565 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm -> Uint63.t -> bool) =
        fun a0 -> Kernel_memory_provider.in_resv

      (* native kernel_image_mapping_root_primitives.borrow_allocator *)
      let soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_626f72726f775f616c6c6f6361746f72 : (unit) -> ((Uint63.t, Uint63.t option) Soma_effect.callback -> Uint63.t -> Uint63.t option) =
        fun a0 -> Fun.id

      (* native kernel_image_mapping_root_primitives.shared_logger *)
      let soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_7368617265645f6c6f67676572 : (unit) -> ((Soma_callable_73e6dc5ae261e01d50c8ae0686d53178913e1dc6cc4828b216bce270d3524336.t, unit) Soma_effect.callback -> unit) =
        fun a0 -> Log.info

      (* native kernel_image_mapping_root_primitives.shared_lookup *)
      let soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_7368617265645f6c6f6f6b7570 : (unit) -> (Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t option) =
        fun a0 -> shared_lookup

      (* native kernel_image_mapping_root_primitives.missing_memory *)
      let soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_6d697373696e675f6d656d6f7279 : (unit) -> (unit -> unit -> Uint63.t option) =
        fun a0 -> (fun () -> fun () -> Stdlib.raise (Stdlib.Assert_failure (__FILE__, 1826, 42)))

      (* native kernel_image_mapping_root_primitives.image_segments *)
      let soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_696d6167655f7365676d656e7473 : (unit) -> ((Uint63.t * Uint63.t * bool) list -> ((Uint63.t * Uint63.t) * bool) list) =
        fun a0 -> Kernel_image_provider.segments

      (* native kernel_image_mapping_root_primitives.release *)
      let soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_72656c65617365 : (unit) -> (Uint63.t -> Uint63.t -> unit) =
        fun a0 -> Mem.release

      (* native kernel_image_mapping_root_primitives.reserve *)
      let soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_72657365727665 : (unit) -> (Uint63.t -> Uint63.t -> bool) =
        fun a0 -> Mem.reserve_at

      (* native kernel_image_mapping_root_primitives.get_fd *)
      let soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_6765745f6664 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> Kernel_objects.Layout.fd option) =
        fun a0 -> get_fd

      (* native kernel_image_mapping_root_primitives.memset *)
      let soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_6d656d736574 : (unit) -> (Uint63.t -> Uint63.t -> Uint63.t -> unit) =
        fun a0 -> Guest.memset

      (* native kernel_image_mapping_root_primitives.shared *)
      let soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_736861726564 : (unit) -> ((Uint63.t, (Uint63.t * Uint63.t * Uint63.t) list) Soma_effect.table) =
        fun a0 -> shared_maps

      (* native kernel_image_mapping_root_primitives.memory_entry *)
      let soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_6d656d6f72795f656e747279 : (unit) -> ((unit -> Uint63.t option) -> ((Uint63.t, Uint63.t option) Soma_effect.callback * (((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm -> Uint63.t) * ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> Uint63.t) * (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm -> Uint63.t -> Uint63.t -> Uint63.t -> unit))) * ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm) * Soma_callable_22b752cd65b985ae42baf483757655d02945bbb2432fcf7c060e7d8eefe31454.t)))) =
        fun a0 -> Kernel_memory_root.providers

      (* native kernel_image_mapping_root_primitives.images_entry *)
      let soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_696d616765735f656e747279 : (unit) -> (unit -> (Uint63.t, Soma_algebraic_6b0f11d99f5b8d368f1bad6dea0ace4b4d5f03dafc65100a84e5e0ebbb3069e7.fimg) Soma_effect.table) =
        fun a0 -> Kernel_runtime_slots.fixed_images

      (* native kernel_image_mapping_root_primitives.high_logger *)
      let soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_686967685f6c6f67676572 : (unit) -> ((Soma_callable_abb9e8bd73e0049954017622d892f76dc1a597f773085f810c7b6f6d3ae84d3e.t, unit) Soma_effect.callback -> unit) =
        fun a0 -> Log.info

      (* native kernel_image_mapping_root_primitives.add_map *)
      let soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_6164645f6d6170 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> Uint63.t -> unit) =
        fun a0 -> add_map

      (* native kernel_image_mapping_root_primitives.shared_log_entry *)
      let soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_7368617265645f6c6f675f656e747279 : (unit) -> (((Soma_callable_73e6dc5ae261e01d50c8ae0686d53178913e1dc6cc4828b216bce270d3524336.t, unit) Soma_effect.callback -> unit) -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> unit) =
        fun a0 -> Kernel_image_logging.image_shared

      (* native kernel_image_logging_native.private_image *)
      let soma_native_6b65726e656c5f696d6167655f6c6f6767696e675f6e6174697665_707269766174655f696d616765 : ((Soma_callable_73e6dc5ae261e01d50c8ae0686d53178913e1dc6cc4828b216bce270d3524336.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * (Uint63.t)))))) -> (unit) =
        fun (a0, (a1, (a2, (a3, (a4, a5))))) -> Fun.id a0 "[%d] fixed-address image %#x-%#x overlaps another program: private %d MiB at %#x" a1 a2 a3 a4 a5

      (* native kernel_image_logging_native.high_reservation *)
      let soma_native_6b65726e656c5f696d6167655f6c6f6767696e675f6e6174697665_686967685f7265736572766174696f6e : ((Soma_callable_abb9e8bd73e0049954017622d892f76dc1a597f773085f810c7b6f6d3ae84d3e.t) * ((Uint63.t) * ((Uint63.t) * (Uint63.t)))) -> (unit) =
        fun (a0, (a1, (a2, a3))) -> Fun.id a0 "[%d] high reservation %#x-%#x" a1 a2 a3

      (* native kernel_image_logging_native.shared_image *)
      let soma_native_6b65726e656c5f696d6167655f6c6f6767696e675f6e6174697665_7368617265645f696d616765 : ((Soma_callable_73e6dc5ae261e01d50c8ae0686d53178913e1dc6cc4828b216bce270d3524336.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * (Uint63.t)))))) -> (unit) =
        fun (a0, (a1, (a2, (a3, (a4, a5))))) -> Fun.id a0 "[%d] second instance of a fixed-address image: private %d MiB at %#x for %#x-%#x" a1 a2 a3 a4 a5

      (* native kernel_objects_native.null_object *)
      let soma_native_6b65726e656c5f6f626a656374735f6e6174697665_6e756c6c5f6f626a656374 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind) =
        fun a0 -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Null

      (* native kernel_memory_provider_primitives.store_state *)
      let soma_native_6b65726e656c5f6d656d6f72795f70726f76696465725f7072696d697469766573_73746f72655f7374617465 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm -> ((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state -> unit) =
        fun a0 -> (fun (record : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm) value -> record.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.high_state <- value)

      (* native kernel_memory_provider_primitives.memory_pages *)
      let soma_native_6b65726e656c5f6d656d6f72795f70726f76696465725f7072696d697469766573_6d656d6f72795f7061676573 : (unit) -> (((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state -> (Uint63.t, Uint63.t) Soma_effect.table) =
        fun a0 -> Kernel_memory.live_pages

      (* native kernel_memory_provider_primitives.with_reservations *)
      let soma_native_6b65726e656c5f6d656d6f72795f70726f76696465725f7072696d697469766573_776974685f7265736572766174696f6e73 : (unit) -> (((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state -> (Uint63.t * Uint63.t) list -> ((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state) =
        fun a0 -> Kernel_memory.space_with_resv

      (* native kernel_memory_provider_primitives.inherited_pages *)
      let soma_native_6b65726e656c5f6d656d6f72795f70726f76696465725f7072696d697469766573_696e686572697465645f7061676573 : (unit) -> (((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state -> (Uint63.t, Uint63.t) Soma_effect.table option) =
        fun a0 -> Kernel_memory.parent_pages

      (* native kernel_memory_provider_primitives.with_current *)
      let soma_native_6b65726e656c5f6d656d6f72795f70726f76696465725f7072696d697469766573_776974685f63757272656e74 : (unit) -> (((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state -> Uint63.t -> ((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state) =
        fun a0 -> Kernel_memory.space_with_cur

      (* native kernel_memory_provider_primitives.with_spare *)
      let soma_native_6b65726e656c5f6d656d6f72795f70726f76696465725f7072696d697469766573_776974685f7370617265 : (unit) -> (((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state -> Uint63.t list -> ((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state) =
        fun a0 -> Kernel_memory.space_with_spare

      (* native kernel_memory_provider_primitives.find_page *)
      let soma_native_6b65726e656c5f6d656d6f72795f70726f76696465725f7072696d697469766573_66696e645f70616765 : (unit) -> ((Uint63.t, Uint63.t) Soma_effect.table -> Uint63.t -> Uint63.t option) =
        fun a0 -> Hashtbl.find_opt

      (* native kernel_memory_provider_primitives.fold_pages *)
      let soma_native_6b65726e656c5f6d656d6f72795f70726f76696465725f7072696d697469766573_666f6c645f7061676573 : (unit) -> ((Uint63.t -> Uint63.t -> (Uint63.t * Uint63.t) list -> (Uint63.t * Uint63.t) list) -> (Uint63.t, Uint63.t) Soma_effect.table -> (Uint63.t * Uint63.t) list -> (Uint63.t * Uint63.t) list) =
        fun a0 -> Hashtbl.fold

      (* native kernel_memory_provider_primitives.load_state *)
      let soma_native_6b65726e656c5f6d656d6f72795f70726f76696465725f7072696d697469766573_6c6f61645f7374617465 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm -> ((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state) =
        fun a0 -> (fun (record : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm) -> record.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.high_state)

      (* native kernel_memory_provider_primitives.with_end *)
      let soma_native_6b65726e656c5f6d656d6f72795f70726f76696465725f7072696d697469766573_776974685f656e64 : (unit) -> (((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state -> Uint63.t -> ((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state) =
        fun a0 -> Kernel_memory.space_with_cur_end

      (* native kernel_memory_provider_primitives.describe *)
      let soma_native_6b65726e656c5f6d656d6f72795f70726f76696465725f7072696d697469766573_6465736372696265 : (unit) -> (((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state -> Kernel_memory.high_state) =
        fun a0 -> Kernel_memory.space_memory_view

      (* native kernel_memory_provider_primitives.count_pages *)
      let soma_native_6b65726e656c5f6d656d6f72795f70726f76696465725f7072696d697469766573_636f756e745f7061676573 : (unit) -> ((Uint63.t, Uint63.t) Soma_effect.table -> Uint63.t) =
        fun a0 -> Hashtbl.length

      (* native kernel_memory_provider_primitives.store_page *)
      let soma_native_6b65726e656c5f6d656d6f72795f70726f76696465725f7072696d697469766573_73746f72655f70616765 : (unit) -> ((Uint63.t, Uint63.t) Soma_effect.table -> Uint63.t -> Uint63.t -> unit) =
        fun a0 -> Hashtbl.replace

      (* native kernel_memory_provider_primitives.build *)
      let soma_native_6b65726e656c5f6d656d6f72795f70726f76696465725f7072696d697469766573_6275696c64 : (unit) -> ((Uint63.t -> Uint63.t -> Uint63.t option) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm -> Kernel_memory.high_state) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm -> Uint63.t -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm -> Uint63.t -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm -> Uint63.t list -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm -> (Uint63.t * Uint63.t) list -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm -> Uint63.t -> Uint63.t option) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm -> Uint63.t -> Uint63.t option) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm -> Uint63.t -> Uint63.t -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm -> Uint63.t -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm -> Uint63.t) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm -> (Uint63.t * Uint63.t) list) -> Soma_handles.exception_value -> (Uint63.t -> Uint63.t -> Uint63.t -> unit) -> (Uint63.t -> Uint63.t -> Uint63.t -> unit) -> (Uint63.t -> Uint63.t -> Uint63.t -> bool) -> (Uint63.t -> Uint63.t -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm) Kernel_memory.effects) =
        fun a0 -> Kernel_memory.build_effects

      (* native kernel_memory_provider_primitives.with_chunks *)
      let soma_native_6b65726e656c5f6d656d6f72795f70726f76696465725f7072696d697469766573_776974685f6368756e6b73 : (unit) -> (((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state -> (Uint63.t * Uint63.t) list -> ((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state) =
        fun a0 -> Kernel_memory.space_with_chunks

      (* native kernel_memory_provider_primitives.remove_page *)
      let soma_native_6b65726e656c5f6d656d6f72795f70726f76696465725f7072696d697469766573_72656d6f76655f70616765 : (unit) -> ((Uint63.t, Uint63.t) Soma_effect.table -> Uint63.t -> unit) =
        fun a0 -> Hashtbl.remove

      (* native kernel_memory_provider_primitives.inside *)
      let soma_native_6b65726e656c5f6d656d6f72795f70726f76696465725f7072696d697469766573_696e73696465 : (unit) -> (Uint63.t -> (Uint63.t * Uint63.t) list -> bool) =
        fun a0 -> Kernel_policy.in_reservations

      (* native kernel_memory_provider_primitives.memory_reservations *)
      let soma_native_6b65726e656c5f6d656d6f72795f70726f76696465725f7072696d697469766573_6d656d6f72795f7265736572766174696f6e73 : (unit) -> (((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state -> (Uint63.t * Uint63.t) list) =
        fun a0 -> Kernel_memory.reservations

      (* native kernel_memory_provider_primitives.remove *)
      let soma_native_6b65726e656c5f6d656d6f72795f70726f76696465725f7072696d697469766573_72656d6f7665 : (unit) -> (Uint63.t -> Uint63.t -> (Uint63.t * Uint63.t) list -> (Uint63.t * Uint63.t) list) =
        fun a0 -> Kernel_policy.remove_ranges

      (* native kernel_high_provider_primitives.build *)
      let soma_native_6b65726e656c5f686967685f70726f76696465725f7072696d697469766573_6275696c64 : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Uint63.t) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Uint63.t) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm option) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Guest.space option) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Uint63.t -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> ((Uint63.t * Uint63.t) * Uint63.t) option -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm option -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Guest.space option -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) -> (Uint63.t -> Uint63.t -> (Uint63.t, Uint63.t) Soma_effect.table -> ((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state) -> (Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> (Uint63.t, Uint63.t) Soma_effect.table -> ((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state option -> ((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm -> ((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state) -> (((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm) -> (Uint63.t -> Uint63.t -> Uint63.t -> (Uint63.t -> Uint63.t) -> Uint63.t -> Uint63.t -> Guest.space) -> (Guest.space -> ((Uint63.t * Uint63.t) * Uint63.t)) -> Uint63.t -> Uint63.t -> (unit -> Uint63.t) -> (Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t) -> (Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t) -> (Uint63.t -> (Uint63.t, Uint63.t) Soma_effect.table) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> Uint63.t) -> Soma_handles.exception_value -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, ((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state, Guest.space) Kernel_high_init.operations) =
        fun a0 -> Kernel_high_init.build_live_operations

      (* native kernel_high_provider_primitives.store_window *)
      let soma_native_6b65726e656c5f686967685f70726f76696465725f7072696d697469766573_73746f72655f77696e646f77 : (unit) -> (Soma_algebraic_84d1dd4ba5ee8292b9a8835aa4dfe72edf958d496ee4f9224f69761a980ff162.space -> Guest.space) =
        fun a0 -> Fun.id

      (* native kernel_high_provider_primitives.make_window *)
      let soma_native_6b65726e656c5f686967685f70726f76696465725f7072696d697469766573_6d616b655f77696e646f77 : (unit) -> (Uint63.t -> Uint63.t -> Uint63.t -> (Uint63.t -> Uint63.t) -> Uint63.t -> Uint63.t -> Soma_algebraic_84d1dd4ba5ee8292b9a8835aa4dfe72edf958d496ee4f9224f69761a980ff162.space) =
        fun a0 -> (fun p0 p1 p2 p3 p4 p5 -> ({ Soma_algebraic_84d1dd4ba5ee8292b9a8835aa4dfe72edf958d496ee4f9224f69761a980ff162.lo = p0; Soma_algebraic_84d1dd4ba5ee8292b9a8835aa4dfe72edf958d496ee4f9224f69761a980ff162.hi = p1; Soma_algebraic_84d1dd4ba5ee8292b9a8835aa4dfe72edf958d496ee4f9224f69761a980ff162.delta = p2; Soma_algebraic_84d1dd4ba5ee8292b9a8835aa4dfe72edf958d496ee4f9224f69761a980ff162.page = p3; Soma_algebraic_84d1dd4ba5ee8292b9a8835aa4dfe72edf958d496ee4f9224f69761a980ff162.cow_lo = p4; Soma_algebraic_84d1dd4ba5ee8292b9a8835aa4dfe72edf958d496ee4f9224f69761a980ff162.cow_hi = p5 } : Soma_algebraic_84d1dd4ba5ee8292b9a8835aa4dfe72edf958d496ee4f9224f69761a980ff162.space))

      (* native kernel_high_provider_primitives.process_id *)
      let soma_native_6b65726e656c5f686967685f70726f76696465725f7072696d697469766573_70726f636573735f6964 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Uint63.t) =
        fun a0 -> Kernel_process.read_pid

      (* native kernel_high_provider_primitives.with_window *)
      let soma_native_6b65726e656c5f686967685f70726f76696465725f7072696d697469766573_776974685f77696e646f77 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Guest.space option -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> Kernel_process.with_gspace

      (* native kernel_high_provider_primitives.fork_state *)
      let soma_native_6b65726e656c5f686967685f70726f76696465725f7072696d697469766573_666f726b5f7374617465 : (unit) -> (Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> (Uint63.t, Uint63.t) Soma_effect.table -> ((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state option -> ((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state) =
        fun a0 -> Kernel_memory.space_fork

      (* native kernel_high_provider_primitives.space_high *)
      let soma_native_6b65726e656c5f686967685f70726f76696465725f7072696d697469766573_73706163655f68696768 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm option) =
        fun a0 -> Kernel_process.read_high_memory

      (* native kernel_high_provider_primitives.space_root *)
      let soma_native_6b65726e656c5f686967685f70726f76696465725f7072696d697469766573_73706163655f726f6f74 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Uint63.t) =
        fun a0 -> Kernel_process.read_space

      (* native kernel_high_provider_primitives.new_state *)
      let soma_native_6b65726e656c5f686967685f70726f76696465725f7072696d697469766573_6e65775f7374617465 : (unit) -> (Uint63.t -> Uint63.t -> (Uint63.t, Uint63.t) Soma_effect.table -> ((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state) =
        fun a0 -> Kernel_memory.space_initial

      (* native kernel_high_provider_primitives.load_window *)
      let soma_native_6b65726e656c5f686967685f70726f76696465725f7072696d697469766573_6c6f61645f77696e646f77 : (unit) -> (Guest.space -> Soma_algebraic_84d1dd4ba5ee8292b9a8835aa4dfe72edf958d496ee4f9224f69761a980ff162.space) =
        fun a0 -> Fun.id

      (* native kernel_high_provider_primitives.space_window *)
      let soma_native_6b65726e656c5f686967685f70726f76696465725f7072696d697469766573_73706163655f77696e646f77 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Guest.space option) =
        fun a0 -> Kernel_process.read_guest_window

      (* native kernel_high_provider_primitives.window_delta *)
      let soma_native_6b65726e656c5f686967685f70726f76696465725f7072696d697469766573_77696e646f775f64656c7461 : (unit) -> (Soma_algebraic_84d1dd4ba5ee8292b9a8835aa4dfe72edf958d496ee4f9224f69761a980ff162.space -> Uint63.t) =
        fun a0 -> (fun (record : Soma_algebraic_84d1dd4ba5ee8292b9a8835aa4dfe72edf958d496ee4f9224f69761a980ff162.space) -> record.Soma_algebraic_84d1dd4ba5ee8292b9a8835aa4dfe72edf958d496ee4f9224f69761a980ff162.delta)

      (* native kernel_high_provider_primitives.get_high *)
      let soma_native_6b65726e656c5f686967685f70726f76696465725f7072696d697469766573_6765745f68696768 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm -> ((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state) =
        fun a0 -> (fun (record : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm) -> record.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.high_state)

      (* native kernel_high_provider_primitives.get_proc *)
      let soma_native_6b65726e656c5f686967685f70726f76696465725f7072696d697469766573_6765745f70726f63 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> (fun (record : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) -> record.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.process_state)

      (* native kernel_high_provider_primitives.put_proc *)
      let soma_native_6b65726e656c5f686967685f70726f76696465725f7072696d697469766573_7075745f70726f63 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> unit) =
        fun a0 -> (fun (record : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) value -> record.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.process_state <- value)

      (* native kernel_high_provider_primitives.window_hi *)
      let soma_native_6b65726e656c5f686967685f70726f76696465725f7072696d697469766573_77696e646f775f6869 : (unit) -> (Soma_algebraic_84d1dd4ba5ee8292b9a8835aa4dfe72edf958d496ee4f9224f69761a980ff162.space -> Uint63.t) =
        fun a0 -> (fun (record : Soma_algebraic_84d1dd4ba5ee8292b9a8835aa4dfe72edf958d496ee4f9224f69761a980ff162.space) -> record.Soma_algebraic_84d1dd4ba5ee8292b9a8835aa4dfe72edf958d496ee4f9224f69761a980ff162.hi)

      (* native kernel_high_provider_primitives.window_lo *)
      let soma_native_6b65726e656c5f686967685f70726f76696465725f7072696d697469766573_77696e646f775f6c6f : (unit) -> (Soma_algebraic_84d1dd4ba5ee8292b9a8835aa4dfe72edf958d496ee4f9224f69761a980ff162.space -> Uint63.t) =
        fun a0 -> (fun (record : Soma_algebraic_84d1dd4ba5ee8292b9a8835aa4dfe72edf958d496ee4f9224f69761a980ff162.space) -> record.Soma_algebraic_84d1dd4ba5ee8292b9a8835aa4dfe72edf958d496ee4f9224f69761a980ff162.lo)

      (* native kernel_high_provider_primitives.make_high *)
      let soma_native_6b65726e656c5f686967685f70726f76696465725f7072696d697469766573_6d616b655f68696768 : (unit) -> (((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm) =
        fun a0 -> (fun p0 -> ({ Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.high_state = p0 } : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm))

      (* native kernel_high_provider_primitives.with_owned *)
      let soma_native_6b65726e656c5f686967685f70726f76696465725f7072696d697469766573_776974685f6f776e6564 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> ((Uint63.t * Uint63.t) * Uint63.t) option -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> Kernel_process.with_owned_space

      (* native kernel_high_provider_primitives.with_high *)
      let soma_native_6b65726e656c5f686967685f70726f76696465725f7072696d697469766573_776974685f68696768 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm option -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> Kernel_process.with_hvm

      (* native kernel_high_provider_primitives.with_root *)
      let soma_native_6b65726e656c5f686967685f70726f76696465725f7072696d697469766573_776974685f726f6f74 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Uint63.t -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> Kernel_process.with_space

      (* native guest_layout_native.get_space *)
      let soma_native_67756573745f6c61796f75745f6e6174697665_6765745f7370616365 : (unit) -> ((Soma_algebraic_84d1dd4ba5ee8292b9a8835aa4dfe72edf958d496ee4f9224f69761a980ff162.space) Lwt.key -> Soma_algebraic_84d1dd4ba5ee8292b9a8835aa4dfe72edf958d496ee4f9224f69761a980ff162.space option) =
        fun a0 -> Lwt.get

      (* native guest_layout_native.new_space_key *)
      let soma_native_67756573745f6c61796f75745f6e6174697665_6e65775f73706163655f6b6579 : (unit) -> ((Soma_algebraic_84d1dd4ba5ee8292b9a8835aa4dfe72edf958d496ee4f9224f69761a980ff162.space) Lwt.key) =
        fun a0 -> Lwt.new_key a0

      (* native guest_layout_native.fault_value *)
      let soma_native_67756573745f6c61796f75745f6e6174697665_6661756c745f76616c7565 : (unit) -> (Soma_handles.exception_value) =
        fun a0 -> Soma_algebraic_84d1dd4ba5ee8292b9a8835aa4dfe72edf958d496ee4f9224f69761a980ff162.Fault

      (* native guest_layout_native.register_fault *)
      let soma_native_67756573745f6c61796f75745f6e6174697665_72656769737465725f6661756c74 : ((string) * (Soma_handles.exception_value)) -> (unit) =
        fun (a0, a1) -> Callback.register_exception a0 a1

      (* native guest_layout_native.use_space *)
      let soma_native_67756573745f6c61796f75745f6e6174697665_7573655f7370616365 : 'r. (unit) -> ((Soma_algebraic_84d1dd4ba5ee8292b9a8835aa4dfe72edf958d496ee4f9224f69761a980ff162.space) Lwt.key -> Soma_algebraic_84d1dd4ba5ee8292b9a8835aa4dfe72edf958d496ee4f9224f69761a980ff162.space option -> (unit -> 'r) -> 'r) =
        fun a0 -> Lwt.with_value

    end
    (* Generated from soma/kernel_image_mapping_root.soma and its checked .exp; do not edit. *)

    type __ = Obj.t


    let __soma_brand_unit0 = object end


    let __soma_brand_bool = object end


    let __soma_brand_nat = object end


    let __soma_brand_option = object end


    let __soma_brand_prod = object end


    let __soma_brand_list = object end


    let __soma_brand_promise = object end


    let __soma_brand_deferred = object end


    let __soma_brand_reference = object end


    let __soma_brand_exception_value = object end


    let __soma_brand_ascii = object end


    let __soma_brand_string = object end


    let __soma_brand_callback = object end


    let __soma_brand_vector = object end


    let __soma_brand_text_buffer = object end


    let __soma_brand_table = object end


    let __soma_brand_triple = object end


    let __soma_brand_progress = object end


    let __soma_brand_program = object end
    let __soma_brand_entry = object end

    type descriptor = Kernel_objects.Layout.fd

    type proc =
      Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc

    type hvm =
      Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm

    type node =
      Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node

    type fimg =
      Soma_algebraic_6b0f11d99f5b8d368f1bad6dea0ace4b4d5f03dafc65100a84e5e0ebbb3069e7.fimg

    type child_factory =
      Soma_callable_22b752cd65b985ae42baf483757655d02945bbb2432fcf7c060e7d8eefe31454.t

    type outcome = Kernel_image.image_result

    type 'f effects = 'f Kernel_image.effects

    type claim_result =
      Soma_variant_c91be53eef1c98edc9a079d191cbf668c082f838d91317d751f22da5f4cf2bb0.t

    type memory_operations = Kernel_image.memory_operations

    type image_claim =
      Soma_callable_abc636557e43cd292da527b58dd5a97466230dc23e20b6e408d2bd6eb387577e.t

    type mapping_state = Kernel_mapping.mapping_state

    type 'n effects0 = 'n Kernel_mapping.effects

    type image_output =
      Soma_callable_73e6dc5ae261e01d50c8ae0686d53178913e1dc6cc4828b216bce270d3524336.t

    type reservation_output =
      Soma_callable_abb9e8bd73e0049954017622d892f76dc1a597f773085f810c7b6f6d3ae84d3e.t

    type images_entry_signature = unit -> (Uint63.t, fimg) Soma_effect.table

    (** val images_entry : (unit, images_entry_signature) Soma_effect.callback **)

    let images_entry = Kernel_image_mapping_root_bindings.soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_696d616765735f656e747279

    type inside_value_signature = hvm -> Uint63.t -> bool

    (** val inside_value : (unit, inside_value_signature) Soma_effect.callback **)

    let inside_value = Kernel_image_mapping_root_bindings.soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_696e736964655f76616c7565

    type memory_entry_signature =
      (unit -> Uint63.t option) -> (Uint63.t, Uint63.t option)
      Soma_effect.callback * (((hvm -> Uint63.t) * ((proc -> Uint63.t ->
      Uint63.t) * (hvm -> Uint63.t -> Uint63.t -> Uint63.t -> unit))) * ((proc ->
      hvm) * child_factory))

    (** val memory_entry : (unit, memory_entry_signature) Soma_effect.callback **)

    let memory_entry = Kernel_image_mapping_root_bindings.soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_6d656d6f72795f656e747279

    type remove_value_signature = hvm -> Uint63.t -> Uint63.t -> unit

    (** val remove_value : (unit, remove_value_signature) Soma_effect.callback **)

    let remove_value = Kernel_image_mapping_root_bindings.soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_72656d6f76655f76616c7565

    type image_entry_signature =
      (Uint63.t, fimg) Soma_effect.table -> (Uint63.t -> Uint63.t -> bool) ->
      (Uint63.t -> Uint63.t option) -> (Uint63.t -> Uint63.t -> unit) ->
      (Uint63.t -> Uint63.t -> bool) -> (Uint63.t -> Uint63.t ->
      (Uint63.t * Uint63.t) list) -> (proc -> Uint63.t -> Uint63.t -> unit) ->
      (proc -> Uint63.t -> Uint63.t) -> (proc -> Uint63.t -> Uint63.t -> Uint63.t
      -> Uint63.t -> unit) -> (proc -> Uint63.t -> Uint63.t -> Uint63.t ->
      Uint63.t -> unit) -> proc -> fimg effects

    (** val image_entry : (unit, image_entry_signature) Soma_effect.callback **)

    let image_entry = Kernel_image_mapping_root_bindings.soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_696d6167655f656e747279

    type image_api_signature =
      memory_operations -> (proc -> fimg effects) -> ((proc -> Uint63.t
      list) * ((proc -> (Uint63.t * Uint63.t) list) * (proc ->
      Uint63.t * ((Uint63.t * (Uint63.t * Uint63.t) list)
      option * ((Uint63.t * Uint63.t) * Uint63.t) option)))) -> ((Uint63.t,
      Uint63.t, bool) Soma_effect.triple list -> ((Uint63.t * Uint63.t) * bool)
      list) -> (proc -> outcome -> claim_result) -> (proc -> unit) * ((proc ->
      unit) * ((proc -> unit) * image_claim))

    (** val image_api : (unit, image_api_signature) Soma_effect.callback **)

    let image_api = Kernel_image_mapping_root_bindings.soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_696d6167655f617069

    type image_state_signature =
      (proc -> Uint63.t list) * ((proc -> (Uint63.t * Uint63.t) list) * (proc ->
      Uint63.t * ((Uint63.t * (Uint63.t * Uint63.t) list)
      option * ((Uint63.t * Uint63.t) * Uint63.t) option)))

    (** val image_state : (unit, image_state_signature) Soma_effect.callback **)

    let image_state = Kernel_image_mapping_root_bindings.soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_696d6167655f7374617465

    type image_segments_signature =
      (Uint63.t, Uint63.t, bool) Soma_effect.triple list ->
      ((Uint63.t * Uint63.t) * bool) list

    (** val image_segments :
        (unit, image_segments_signature) Soma_effect.callback **)

    let image_segments = Kernel_image_mapping_root_bindings.soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_696d6167655f7365676d656e7473

    type image_claim_signature = proc -> outcome -> claim_result

    (** val image_claim0 : (unit, image_claim_signature) Soma_effect.callback **)

    let image_claim0 = Kernel_image_mapping_root_bindings.soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_696d6167655f636c61696d

    type mapping_state_signature = proc -> mapping_state

    (** val mapping_state0 :
        (unit, mapping_state_signature) Soma_effect.callback **)

    let mapping_state0 = Kernel_image_mapping_root_bindings.soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_6d617070696e675f7374617465

    type mapping_entry_signature =
      (Uint63.t, (Uint63.t, Uint63.t, Uint63.t) Soma_effect.triple list)
      Soma_effect.table -> bool Soma_handles.reference -> (Uint63.t -> Uint63.t
      -> bool) -> (Uint63.t -> Uint63.t -> bool) -> (Uint63.t -> Uint63.t option)
      -> (proc -> Uint63.t -> descriptor option) -> (Uint63.t -> Uint63.t ->
      Uint63.t -> Uint63.t option) -> (proc -> Uint63.t -> Uint63.t -> unit) ->
      (proc -> Uint63.t -> Uint63.t -> unit) -> (proc -> hvm) -> (hvm -> Uint63.t
      -> Uint63.t -> Uint63.t -> unit) -> (hvm -> Uint63.t -> Uint63.t -> unit)
      -> (proc -> Uint63.t -> Uint63.t -> unit) -> (Uint63.t -> Uint63.t ->
      Uint63.t -> unit) -> (Uint63.t -> Uint63.t -> Uint63.t -> unit) -> (unit ->
      unit) -> (unit -> hvm) -> proc -> node effects0

    (** val mapping_entry :
        (unit, mapping_entry_signature) Soma_effect.callback **)

    let mapping_entry = Kernel_image_mapping_root_bindings.soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_6d617070696e675f656e747279

    type shared_log_entry_signature =
      ((image_output, unit) Soma_effect.callback -> unit) -> proc -> Uint63.t ->
      Uint63.t -> Uint63.t -> Uint63.t -> unit

    (** val shared_log_entry :
        (unit, shared_log_entry_signature) Soma_effect.callback **)

    let shared_log_entry = Kernel_image_mapping_root_bindings.soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_7368617265645f6c6f675f656e747279

    type private_log_entry_signature =
      ((image_output, unit) Soma_effect.callback -> unit) -> proc -> Uint63.t ->
      Uint63.t -> Uint63.t -> Uint63.t -> unit

    (** val private_log_entry :
        (unit, private_log_entry_signature) Soma_effect.callback **)

    let private_log_entry = Kernel_image_mapping_root_bindings.soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_707269766174655f6c6f675f656e747279

    type high_log_entry_signature =
      ((reservation_output, unit) Soma_effect.callback -> unit) -> proc ->
      Uint63.t -> Uint63.t -> unit

    (** val high_log_entry :
        (unit, high_log_entry_signature) Soma_effect.callback **)

    let high_log_entry = Kernel_image_mapping_root_bindings.soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_686967685f6c6f675f656e747279

    type is_free_type = Uint63.t -> Uint63.t -> bool

    (** val is_free : (unit, is_free_type) Soma_effect.callback **)

    let is_free = Kernel_image_mapping_root_bindings.soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_69735f66726565

    type release_type = Uint63.t -> Uint63.t -> unit

    (** val release : (unit, release_type) Soma_effect.callback **)

    let release = Kernel_image_mapping_root_bindings.soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_72656c65617365

    type reserve_type = Uint63.t -> Uint63.t -> bool

    (** val reserve : (unit, reserve_type) Soma_effect.callback **)

    let reserve = Kernel_image_mapping_root_bindings.soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_72657365727665

    type holes_type = Uint63.t -> Uint63.t -> (Uint63.t * Uint63.t) list

    (** val holes : (unit, holes_type) Soma_effect.callback **)

    let holes = Kernel_image_mapping_root_bindings.soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_686f6c6573

    type add_map_type = proc -> Uint63.t -> Uint63.t -> unit

    (** val add_map : (unit, add_map_type) Soma_effect.callback **)

    let add_map = Kernel_image_mapping_root_bindings.soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_6164645f6d6170

    type image_memory_type = memory_operations

    (** val image_memory : (unit, image_memory_type) Soma_effect.callback **)

    let image_memory = Kernel_image_mapping_root_bindings.soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_696d6167655f6d656d6f7279

    type shared_type =
      (Uint63.t, (Uint63.t, Uint63.t, Uint63.t) Soma_effect.triple list)
      Soma_effect.table

    (** val shared : (unit, shared_type) Soma_effect.callback **)

    let shared = Kernel_image_mapping_root_bindings.soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_736861726564

    type trace_type = bool Soma_handles.reference

    (** val trace : (unit, trace_type) Soma_effect.callback **)

    let trace = Kernel_image_mapping_root_bindings.soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_7472616365

    type get_fd_type = proc -> Uint63.t -> descriptor option

    (** val get_fd : (unit, get_fd_type) Soma_effect.callback **)

    let get_fd = Kernel_image_mapping_root_bindings.soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_6765745f6664

    type shared_lookup_type = Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t option

    (** val shared_lookup : (unit, shared_lookup_type) Soma_effect.callback **)

    let shared_lookup = Kernel_image_mapping_root_bindings.soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_7368617265645f6c6f6f6b7570

    type remove_range_type = proc -> Uint63.t -> Uint63.t -> unit

    (** val remove_range : (unit, remove_range_type) Soma_effect.callback **)

    let remove_range = Kernel_image_mapping_root_bindings.soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_72656d6f76655f72616e6765

    type memmove_type = Uint63.t -> Uint63.t -> Uint63.t -> unit

    (** val memmove : (unit, memmove_type) Soma_effect.callback **)

    let memmove = Kernel_image_mapping_root_bindings.soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_6d656d6d6f7665

    type memset_type = Uint63.t -> Uint63.t -> Uint63.t -> unit

    (** val memset : (unit, memset_type) Soma_effect.callback **)

    let memset = Kernel_image_mapping_root_bindings.soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_6d656d736574

    type sync_type = unit -> unit

    (** val sync : (unit, sync_type) Soma_effect.callback **)

    let sync = Kernel_image_mapping_root_bindings.soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_73796e63

    type shared_logger_type = (image_output, unit) Soma_effect.callback -> unit

    (** val shared_logger : (unit, shared_logger_type) Soma_effect.callback **)

    let shared_logger = Kernel_image_mapping_root_bindings.soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_7368617265645f6c6f67676572

    type private_logger_type = (image_output, unit) Soma_effect.callback -> unit

    (** val private_logger : (unit, private_logger_type) Soma_effect.callback **)

    let private_logger = Kernel_image_mapping_root_bindings.soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_707269766174655f6c6f67676572

    type high_logger_type =
      (reservation_output, unit) Soma_effect.callback -> unit

    (** val high_logger : (unit, high_logger_type) Soma_effect.callback **)

    let high_logger = Kernel_image_mapping_root_bindings.soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_686967685f6c6f67676572

    type missing_memory_type = unit -> Uint63.t option

    (** val missing_memory :
        (unit, unit -> missing_memory_type) Soma_effect.callback **)

    let missing_memory = Kernel_image_mapping_root_bindings.soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_6d697373696e675f6d656d6f7279

    (** val missing_mapping : (unit, unit -> unit -> hvm) Soma_effect.callback **)

    let missing_mapping = Kernel_image_mapping_root_bindings.soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_6d697373696e675f6d617070696e67

    (** val borrow_allocator :
        (unit, (Uint63.t, Uint63.t option) Soma_effect.callback -> Uint63.t ->
        Uint63.t option) Soma_effect.callback **)

    let borrow_allocator = Kernel_image_mapping_root_bindings.soma_native_6b65726e656c5f696d6167655f6d617070696e675f726f6f745f7072696d697469766573_626f72726f775f616c6c6f6361746f72

    (** val body :
        ((Uint63.t, fimg)
        Soma_effect.table * (inside_value_signature * (((Uint63.t -> Uint63.t
        option) * (((hvm -> Uint63.t) * ((proc -> Uint63.t -> Uint63.t) * (hvm ->
        Uint63.t -> Uint63.t -> Uint63.t -> unit))) * ((proc ->
        hvm) * child_factory))) * (remove_value_signature * ((proc -> fimg
        effects) * (((proc -> unit) * ((proc -> unit) * ((proc ->
        unit) * image_claim))) * (mapping_state_signature * ((proc -> Uint63.t ->
        Uint63.t -> unit) * (proc -> node effects0))))))))) Soma_effect.entry **)

    let body =
      Soma_effect.export (Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic images_entry), (Obj.magic ()))), (fun images_entry0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic inside_value),
        (Obj.magic ()))), (fun inside_value0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic memory_entry), (Obj.magic ()))),
        (fun memory_entry0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic remove_value), (Obj.magic ()))), (fun remove_value0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic image_entry),
        (Obj.magic ()))), (fun image_entry0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic image_api), (Obj.magic ()))),
        (fun image_api0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic image_state), (Obj.magic ()))), (fun image_state0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic image_segments),
        (Obj.magic ()))), (fun image_segments0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic image_claim0), (Obj.magic ()))),
        (fun image_claim1 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic mapping_state0), (Obj.magic ()))), (fun mapping_state1 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic mapping_entry),
        (Obj.magic ()))), (fun mapping_entry0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic shared_log_entry),
        (Obj.magic ()))), (fun shared_log_entry0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic private_log_entry),
        (Obj.magic ()))), (fun private_log_entry0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic high_log_entry),
        (Obj.magic ()))), (fun high_log_entry0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic is_free), (Obj.magic ()))),
        (fun is_free0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic release), (Obj.magic ()))), (fun release0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic reserve), (Obj.magic ()))),
        (fun reserve0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic holes), (Obj.magic ()))), (fun holes0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic add_map), (Obj.magic ()))),
        (fun add_map0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic image_memory), (Obj.magic ()))), (fun image_memory0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic shared),
        (Obj.magic ()))), (fun shared0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic trace), (Obj.magic ()))),
        (fun trace0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic get_fd), (Obj.magic ()))), (fun get_fd0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic shared_lookup), (Obj.magic ()))),
        (fun shared_lookup0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic remove_range), (Obj.magic ()))), (fun remove_range0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic memmove),
        (Obj.magic ()))), (fun memmove0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic memset), (Obj.magic ()))),
        (fun memset0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic sync), (Obj.magic ()))), (fun sync0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic shared_logger), (Obj.magic ()))),
        (fun shared_logger0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic private_logger), (Obj.magic ()))), (fun private_logger0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic high_logger),
        (Obj.magic ()))), (fun high_logger0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic missing_memory),
        (Obj.magic ()))), (fun missing_memory0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic missing_mapping),
        (Obj.magic ()))), (fun missing_mapping0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic borrow_allocator),
        (Obj.magic ()))), (fun borrow_allocator0 ->
        let images = Obj.magic images_entry0 () in
        let invalid_memory = Obj.magic missing_memory0 () in
        let (allocate, p) = Obj.magic memory_entry0 invalid_memory in
        let (p0, p1) = p in
        let (frame, p2) = p0 in
        let (page, release_high) = p2 in
        let (ensure, child) = p1 in
        let allocate0 = Obj.magic borrow_allocator0 allocate in
        let log_private = Obj.magic private_log_entry0 private_logger0 in
        let log_shared = Obj.magic shared_log_entry0 shared_logger0 in
        let image_effects =
          Obj.magic image_entry0 images is_free0 allocate0 release0 reserve0
            holes0 add_map0 page log_shared log_private
        in
        let image_operations =
          Obj.magic image_api0 image_memory0 image_effects image_state0
            image_segments0 image_claim1
        in
        let log_high = Obj.magic high_log_entry0 high_logger0 in
        let invalid_mapping = Obj.magic missing_mapping0 () in
        let mapping_effects =
          Obj.magic mapping_entry0 shared0 trace0 is_free0 reserve0 allocate0
            get_fd0 shared_lookup0 add_map0 remove_range0 ensure release_high
            remove_value0 log_high memmove0 memset0 sync0 invalid_mapping
        in
        Soma_effect.return (images, ((Obj.magic inside_value0), ((allocate0,
        ((frame, (page, release_high)), (ensure, child))),
        ((Obj.magic remove_value0), (image_effects, (image_operations,
        ((Obj.magic mapping_state1), (log_high, mapping_effects)))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))

    (** val soma_main :
        unit -> ((Uint63.t, fimg)
        Soma_effect.table * (inside_value_signature * (((Uint63.t -> Uint63.t
        option) * (((hvm -> Uint63.t) * ((proc -> Uint63.t -> Uint63.t) * (hvm ->
        Uint63.t -> Uint63.t -> Uint63.t -> unit))) * ((proc ->
        hvm) * child_factory))) * (remove_value_signature * ((proc -> fimg
        effects) * (((proc -> unit) * ((proc -> unit) * ((proc ->
        unit) * image_claim))) * (mapping_state_signature * ((proc -> Uint63.t ->
        Uint63.t -> unit) * (proc -> node effects0))))))))) Soma_effect.entry **)

    let soma_main _ =
      body

  end in
  Checked.body
(* END SOMA GENERATED KERNEL IMAGE MAPPING ASSEMBLY *)

(* ---------------- process lifecycle ---------------- *)

module Creation=Kernel_creation
(* BEGIN SOMA GENERATED KERNEL LIFECYCLE ASSEMBLY *)
let (futexes, (lifecycle_effects, (futex_wake, (thread_exit, (release_vfork, (proc_exit, (creation_stack, (creation_factory, (creation_effects, (new_proc, new_thread)))))))))) =
  let module Checked : sig
    (* Generated from soma/kernel_lifecycle_root.soma and its checked .exp; do not edit. *)

    type __ = Obj.t


    val __soma_brand_unit0 : < >


    val __soma_brand_bool : < >


    val __soma_brand_nat : < >


    val __soma_brand_option : < >


    val __soma_brand_prod : < >


    val __soma_brand_list : < >


    val __soma_brand_promise : < >


    val __soma_brand_deferred : < >


    val __soma_brand_reference : < >


    val __soma_brand_exception_value : < >


    val __soma_brand_ascii : < >


    val __soma_brand_string : < >


    val __soma_brand_callback : < >


    val __soma_brand_vector : < >


    val __soma_brand_text_buffer : < >


    val __soma_brand_table : < >


    val __soma_brand_triple : < >


    val __soma_brand_progress : < >


    val __soma_brand_program : < >
    val __soma_brand_entry : < >

    type guest_space = Guest.space

    type guest_context = Guest.ctx

    type descriptor = Kernel_objects.Layout.fd

    type 't wakeup = 't Lwt.u

    type ('d, 't, 'w, 'g, 'h, 's) process_state =
      ('d, 't, 'w, 'g, 'h, 's) Kernel_process.process_state

    type proc =
      Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc

    type hvm =
      Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm

    type thread =
      Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread

    type obj =
      Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj

    type ('p, 't, 'w, 'i) effects = ('p, 't, 'w, 'i) Kernel_lifecycle.effects

    type ('p, 't, 's, 'f, 'h, 'c) effects0 =
      ('p, 't, 's, 'f, 'h, 'c) Kernel_creation.effects

    type labelled_process =
      Soma_callable_8e0c493882d71bb726a384b7d6bbc11a8870e4f58c5d394b0800599d4804aa00.t

    type labelled_thread =
      Soma_callable_88a05a20cd31c24b0a2a360b836945327f4c52e3b1b0586468409b17b620ba82.t

    type futex_entry_signature =
      unit -> (Uint63.t, (thread * unit wakeup) list) Soma_effect.table

    val futex_entry : (unit, futex_entry_signature) Soma_effect.callback

    type lifecycle_entry_signature =
      (Uint63.t, (thread * unit wakeup) list) Soma_effect.table -> (Uint63.t,
      proc) Soma_effect.table -> Uint63.t wakeup -> Uint63.t
      Soma_handles.reference -> (Uint63.t -> Uint63.t) -> (guest_space option ->
      (unit, unit) Soma_effect.callback -> unit) -> (obj -> unit) -> (proc ->
      unit) -> (proc -> unit) -> (proc -> unit) -> (unit -> unit) -> (proc,
      thread, unit wakeup, unit -> unit) effects

    val lifecycle_entry : (unit, lifecycle_entry_signature) Soma_effect.callback

    type creation_value_signature =
      (Uint63.t, Uint63.t, Uint63.t) Soma_effect.triple * (Uint63.t
      Soma_handles.reference -> (Uint63.t, proc) Soma_effect.table -> (Uint63.t
      -> (Uint63.t, string) Soma_effect.table) -> (Uint63.t -> (Uint63.t,
      descriptor) Soma_effect.table) -> (proc, thread, ((Uint63.t, descriptor)
      Soma_effect.table, thread, unit wakeup, guest_space, hvm, (Uint63.t,
      string) Soma_effect.table) process_state, (Uint63.t, descriptor)
      Soma_effect.table, (Uint63.t, string) Soma_effect.table, guest_context)
      effects0)

    val creation_value : (unit, creation_value_signature) Soma_effect.callback

    type operations_entry_signature =
      (proc, thread, ((Uint63.t, descriptor) Soma_effect.table, thread, unit
      wakeup, guest_space, hvm, (Uint63.t, string) Soma_effect.table)
      process_state, (Uint63.t, descriptor) Soma_effect.table, (Uint63.t, string)
      Soma_effect.table, guest_context) effects0 ->
      labelled_process * labelled_thread

    val operations_entry : (unit, operations_entry_signature) Soma_effect.callback

    type lifecycle_type = (proc, thread, unit wakeup, unit -> unit) effects

    val wake_entry :
      (unit, lifecycle_type -> Uint63.t -> Uint63.t -> Uint63.t)
      Soma_effect.callback

    val thread_entry :
      (unit, lifecycle_type -> (thread -> thread -> bool) -> thread -> unit)
      Soma_effect.callback

    val vfork_entry : (unit, lifecycle_type -> proc -> unit) Soma_effect.callback

    val exit_entry :
      (unit, lifecycle_type -> (thread -> thread -> bool) -> proc -> Uint63.t ->
      unit) Soma_effect.callback

    type procs_type = (Uint63.t, proc) Soma_effect.table

    val procs : (unit, procs_type) Soma_effect.callback

    type init_exit_type = Uint63.t wakeup

    val init_exit : (unit, init_exit_type) Soma_effect.callback

    type init_pid_type = Uint63.t Soma_handles.reference

    val init_pid : (unit, init_pid_type) Soma_effect.callback

    type translate_type = Uint63.t -> Uint63.t

    val translate : (unit, translate_type) Soma_effect.callback

    type scope_type =
      guest_space option -> (unit, unit) Soma_effect.callback -> unit

    val scope : (unit, scope_type) Soma_effect.callback

    type close_type = obj -> unit

    val close : (unit, close_type) Soma_effect.callback

    type release_type = proc -> unit

    val release : (unit, release_type) Soma_effect.callback

    type leave_type = proc -> unit

    val leave : (unit, leave_type) Soma_effect.callback

    type drop_type = proc -> unit

    val drop : (unit, drop_type) Soma_effect.callback

    type notify_type = unit -> unit

    val notify : (unit, notify_type) Soma_effect.callback

    type counter_type = Uint63.t Soma_handles.reference

    val counter : (unit, counter_type) Soma_effect.callback

    type signals_type = Uint63.t -> (Uint63.t, string) Soma_effect.table

    val signals : (unit, signals_type) Soma_effect.callback

    type descriptors_type = Uint63.t -> (Uint63.t, descriptor) Soma_effect.table

    val descriptors : (unit, descriptors_type) Soma_effect.callback

    val thread_equal : (unit, thread -> thread -> bool) Soma_effect.callback

    val process_equal : (unit, thread -> thread -> bool) Soma_effect.callback

    val body :
      ((Uint63.t, (thread * unit wakeup) list) Soma_effect.table * ((proc,
      thread, unit wakeup, unit -> unit) effects * ((Uint63.t -> Uint63.t ->
      Uint63.t) * ((thread -> unit) * ((proc -> unit) * ((proc -> Uint63.t ->
      unit) * ((Uint63.t, Uint63.t, Uint63.t) Soma_effect.triple * ((Uint63.t
      Soma_handles.reference -> (Uint63.t, proc) Soma_effect.table -> (Uint63.t
      -> (Uint63.t, string) Soma_effect.table) -> (Uint63.t -> (Uint63.t,
      descriptor) Soma_effect.table) -> (proc, thread, ((Uint63.t, descriptor)
      Soma_effect.table, thread, unit wakeup, guest_space, hvm, (Uint63.t,
      string) Soma_effect.table) process_state, (Uint63.t, descriptor)
      Soma_effect.table, (Uint63.t, string) Soma_effect.table, guest_context)
      effects0) * ((proc, thread, ((Uint63.t, descriptor) Soma_effect.table,
      thread, unit wakeup, guest_space, hvm, (Uint63.t, string)
      Soma_effect.table) process_state, (Uint63.t, descriptor) Soma_effect.table,
      (Uint63.t, string) Soma_effect.table, guest_context)
      effects0 * (labelled_process * labelled_thread)))))))))) Soma_effect.entry

    val soma_main :
      unit -> ((Uint63.t, (thread * unit wakeup) list)
      Soma_effect.table * ((proc, thread, unit wakeup, unit -> unit)
      effects * ((Uint63.t -> Uint63.t -> Uint63.t) * ((thread -> unit) * ((proc
      -> unit) * ((proc -> Uint63.t -> unit) * ((Uint63.t, Uint63.t, Uint63.t)
      Soma_effect.triple * ((Uint63.t Soma_handles.reference -> (Uint63.t, proc)
      Soma_effect.table -> (Uint63.t -> (Uint63.t, string) Soma_effect.table) ->
      (Uint63.t -> (Uint63.t, descriptor) Soma_effect.table) -> (proc, thread,
      ((Uint63.t, descriptor) Soma_effect.table, thread, unit wakeup,
      guest_space, hvm, (Uint63.t, string) Soma_effect.table) process_state,
      (Uint63.t, descriptor) Soma_effect.table, (Uint63.t, string)
      Soma_effect.table, guest_context) effects0) * ((proc, thread, ((Uint63.t,
      descriptor) Soma_effect.table, thread, unit wakeup, guest_space, hvm,
      (Uint63.t, string) Soma_effect.table) process_state, (Uint63.t, descriptor)
      Soma_effect.table, (Uint63.t, string) Soma_effect.table, guest_context)
      effects0 * (labelled_process * labelled_thread)))))))))) Soma_effect.entry

  end = struct
    module Kernel_lifecycle_root_bindings = struct
      (* Generated by Soma (toplevel/somaOcamlBindings.ml). *)
      (* Each value that a .definition declares, at its declared type. *)

      (* native kernel_proc_layout_native.read_process_state *)
      let soma_native_6b65726e656c5f70726f635f6c61796f75745f6e6174697665_726561645f70726f636573735f7374617465 : (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> a0.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.process_state

      (* native kernel_proc_layout_native.read_owned_span *)
      let soma_native_6b65726e656c5f70726f635f6c61796f75745f6e6174697665_726561645f6f776e65645f7370616e : (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) -> (((Uint63.t * Uint63.t) * Uint63.t) option) =
        fun a0 -> a0.Kernel_process.proc_owned_space

      (* native kernel_objects_native.null_object *)
      let soma_native_6b65726e656c5f6f626a656374735f6e6174697665_6e756c6c5f6f626a656374 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind) =
        fun a0 -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Null

      (* native kernel_lifecycle_root_primitives.descriptors *)
      let soma_native_6b65726e656c5f6c6966656379636c655f726f6f745f7072696d697469766573_64657363726970746f7273 : (unit) -> (Uint63.t -> (Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table) =
        fun a0 -> (fun value0 -> (Hashtbl.create : Soma_callable_3d8bd009511824fc9f4cfac80f8a1389f84956cf8d342bfa7a5d4401aa6ac815.t) value0)

      (* native kernel_lifecycle_root_primitives.thread_entry *)
      let soma_native_6b65726e656c5f6c6966656379636c655f726f6f745f7072696d697469766573_7468726561645f656e747279 : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, unit -> unit) Kernel_lifecycle.effects -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> bool) -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> unit) =
        fun a0 -> Lifecycle_runtime.terminate_thread

      (* native kernel_lifecycle_root_primitives.thread_equal *)
      let soma_native_6b65726e656c5f6c6966656379636c655f726f6f745f7072696d697469766573_7468726561645f657175616c : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> bool) =
        fun a0 -> Stdlib.( == )

      (* native kernel_lifecycle_root_primitives.lifecycle_entry *)
      let soma_native_6b65726e656c5f6c6966656379636c655f726f6f745f7072696d697469766573_6c6966656379636c655f656e747279 : (unit) -> ((Uint63.t, (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread * (unit) Lwt.u) list) Soma_effect.table -> (Uint63.t, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) Soma_effect.table -> (Uint63.t) Lwt.u -> Uint63.t Soma_handles.reference -> (Uint63.t -> Uint63.t) -> (Guest.space option -> (unit, unit) Soma_effect.callback -> unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> unit) -> (unit -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, unit -> unit) Kernel_lifecycle.effects) =
        fun a0 -> Kernel_lifecycle_provider.make

      (* native kernel_lifecycle_root_primitives.exit_entry *)
      let soma_native_6b65726e656c5f6c6966656379636c655f726f6f745f7072696d697469766573_657869745f656e747279 : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, unit -> unit) Kernel_lifecycle.effects -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> bool) -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> unit) =
        fun a0 -> Lifecycle_runtime.terminate_process

      (* native kernel_lifecycle_root_primitives.futex_entry *)
      let soma_native_6b65726e656c5f6c6966656379636c655f726f6f745f7072696d697469766573_66757465785f656e747279 : (unit) -> (unit -> (Uint63.t, (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread * (unit) Lwt.u) list) Soma_effect.table) =
        fun a0 -> Kernel_runtime_slots.futexes

      (* native kernel_lifecycle_root_primitives.drop *)
      let soma_native_6b65726e656c5f6c6966656379636c655f726f6f745f7072696d697469766573_64726f70 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> unit) =
        fun a0 -> drop_space

      (* native kernel_lifecycle_root_primitives.operations_entry *)
      let soma_native_6b65726e656c5f6c6966656379636c655f726f6f745f7072696d697469766573_6f7065726174696f6e735f656e747279 : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state, (Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, (Uint63.t, string) Soma_effect.table, Guest.ctx) Kernel_creation.effects -> (Soma_callable_8e0c493882d71bb726a384b7d6bbc11a8870e4f58c5d394b0800599d4804aa00.t * Soma_callable_88a05a20cd31c24b0a2a360b836945327f4c52e3b1b0586468409b17b620ba82.t)) =
        fun a0 -> Kernel_creation_provider.operations

      (* native kernel_lifecycle_root_primitives.close *)
      let soma_native_6b65726e656c5f6c6966656379636c655f726f6f745f7072696d697469766573_636c6f7365 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj -> unit) =
        fun a0 -> obj_close

      (* native kernel_lifecycle_root_primitives.leave *)
      let soma_native_6b65726e656c5f6c6966656379636c655f726f6f745f7072696d697469766573_6c65617665 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> unit) =
        fun a0 -> leave_fixed

      (* native kernel_lifecycle_root_primitives.procs *)
      let soma_native_6b65726e656c5f6c6966656379636c655f726f6f745f7072696d697469766573_70726f6373 : (unit) -> ((Uint63.t, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) Soma_effect.table) =
        fun a0 -> procs

      (* native kernel_lifecycle_root_primitives.scope *)
      let soma_native_6b65726e656c5f6c6966656379636c655f726f6f745f7072696d697469766573_73636f7065 : (unit) -> (Guest.space option -> (unit, unit) Soma_effect.callback -> unit) =
        fun a0 -> Guest.with_space

      (* native kernel_lifecycle_root_primitives.creation_value *)
      let soma_native_6b65726e656c5f6c6966656379636c655f726f6f745f7072696d697469766573_6372656174696f6e5f76616c7565 : (unit) -> (((Uint63.t * Uint63.t * Uint63.t) * (Uint63.t Soma_handles.reference -> (Uint63.t, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) Soma_effect.table -> (Uint63.t -> (Uint63.t, string) Soma_effect.table) -> (Uint63.t -> (Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state, (Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, (Uint63.t, string) Soma_effect.table, Guest.ctx) Kernel_creation.effects))) =
        fun a0 -> Kernel_creation_provider.make

      (* native kernel_lifecycle_root_primitives.translate *)
      let soma_native_6b65726e656c5f6c6966656379636c655f726f6f745f7072696d697469766573_7472616e736c617465 : (unit) -> (Uint63.t -> Uint63.t) =
        fun a0 -> Guest.tr

      (* native kernel_lifecycle_root_primitives.release *)
      let soma_native_6b65726e656c5f6c6966656379636c655f726f6f745f7072696d697469766573_72656c65617365 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> unit) =
        fun a0 -> release_all

      (* native kernel_lifecycle_root_primitives.init_exit *)
      let soma_native_6b65726e656c5f6c6966656379636c655f726f6f745f7072696d697469766573_696e69745f65786974 : (unit) -> ((Uint63.t) Lwt.u) =
        fun a0 -> init_exit_u

      (* native kernel_lifecycle_root_primitives.process_equal *)
      let soma_native_6b65726e656c5f6c6966656379636c655f726f6f745f7072696d697469766573_70726f636573735f657175616c : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> bool) =
        fun a0 -> Stdlib.( == )

      (* native kernel_lifecycle_root_primitives.vfork_entry *)
      let soma_native_6b65726e656c5f6c6966656379636c655f726f6f745f7072696d697469766573_76666f726b5f656e747279 : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, unit -> unit) Kernel_lifecycle.effects -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> unit) =
        fun a0 -> Lifecycle_runtime.wake_vfork_parent

      (* native kernel_lifecycle_root_primitives.notify *)
      let soma_native_6b65726e656c5f6c6966656379636c655f726f6f745f7072696d697469766573_6e6f74696679 : (unit) -> (unit -> unit) =
        fun a0 -> notify

      (* native kernel_lifecycle_root_primitives.signals *)
      let soma_native_6b65726e656c5f6c6966656379636c655f726f6f745f7072696d697469766573_7369676e616c73 : (unit) -> (Uint63.t -> (Uint63.t, string) Soma_effect.table) =
        fun a0 -> (fun value0 -> (Hashtbl.create : Soma_callable_936b2adfa92d624890076ae916cdb8013114e401469585f3f6b8f76eaf7a1c96.t) value0)

      (* native kernel_lifecycle_root_primitives.init_pid *)
      let soma_native_6b65726e656c5f6c6966656379636c655f726f6f745f7072696d697469766573_696e69745f706964 : (unit) -> (Uint63.t Soma_handles.reference) =
        fun a0 -> init_pid

      (* native kernel_lifecycle_root_primitives.counter *)
      let soma_native_6b65726e656c5f6c6966656379636c655f726f6f745f7072696d697469766573_636f756e746572 : (unit) -> (Uint63.t Soma_handles.reference) =
        fun a0 -> next_pid

      (* native kernel_lifecycle_root_primitives.wake_entry *)
      let soma_native_6b65726e656c5f6c6966656379636c655f726f6f745f7072696d697469766573_77616b655f656e747279 : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, unit -> unit) Kernel_lifecycle.effects -> Uint63.t -> Uint63.t -> Uint63.t) =
        fun a0 -> Lifecycle_runtime.wake_waiters

      (* native kernel_lifecycle_provider_primitives.thread_set *)
      let soma_native_6b65726e656c5f6c6966656379636c655f70726f76696465725f7072696d697469766573_7468726561645f736574 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread list -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> Kernel_process.with_threads

      (* native kernel_lifecycle_provider_primitives.signal_actions *)
      let soma_native_6b65726e656c5f6c6966656379636c655f70726f76696465725f7072696d697469766573_7369676e616c5f616374696f6e73 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> (Uint63.t, string) Soma_effect.table) =
        fun a0 -> Kernel_process.read_signal_actions

      (* native kernel_lifecycle_provider_primitives.find_process *)
      let soma_native_6b65726e656c5f6c6966656379636c655f70726f76696465725f7072696d697469766573_66696e645f70726f63657373 : (unit) -> ((Uint63.t, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) Soma_effect.table -> Uint63.t -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc option) =
        fun a0 -> Hashtbl.find_opt

      (* native kernel_lifecycle_provider_primitives.thread_clear_tid *)
      let soma_native_6b65726e656c5f6c6966656379636c655f70726f76696465725f7072696d697469766573_7468726561645f636c6561725f746964 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Uint63.t) =
        fun a0 -> (fun (record : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) -> record.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.clear_tid)

      (* native kernel_lifecycle_provider_primitives.with_vfork *)
      let soma_native_6b65726e656c5f6c6966656379636c655f70726f76696465725f7072696d697469766573_776974685f76666f726b : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> (unit) Lwt.u option -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> Kernel_process.with_vfork_waiter

      (* native kernel_lifecycle_provider_primitives.descriptors *)
      let soma_native_6b65726e656c5f6c6966656379636c655f70726f76696465725f7072696d697469766573_64657363726970746f7273 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> (Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table) =
        fun a0 -> Kernel_process.read_fds

      (* native kernel_lifecycle_provider_primitives.thread_alive *)
      let soma_native_6b65726e656c5f6c6966656379636c655f70726f76696465725f7072696d697469766573_7468726561645f616c697665 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> bool) =
        fun a0 -> (fun (record : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) -> record.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.alive)

      (* native kernel_lifecycle_provider_primitives.find_signal *)
      let soma_native_6b65726e656c5f6c6966656379636c655f70726f76696465725f7072696d697469766573_66696e645f7369676e616c : (unit) -> ((Uint63.t, string) Soma_effect.table -> Uint63.t -> string option) =
        fun a0 -> Hashtbl.find_opt

      (* native kernel_lifecycle_provider_primitives.read_state *)
      let soma_native_6b65726e656c5f6c6966656379636c655f70726f76696465725f7072696d697469766573_726561645f7374617465 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> (fun (record : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) -> record.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.process_state)

      (* native kernel_lifecycle_provider_primitives.wake_init *)
      let soma_native_6b65726e656c5f6c6966656379636c655f70726f76696465725f7072696d697469766573_77616b655f696e6974 : (unit) -> ((Uint63.t) Lwt.u -> Uint63.t -> unit) =
        fun a0 -> Lwt.wakeup_later

      (* native kernel_lifecycle_provider_primitives.thread_interrupt *)
      let soma_native_6b65726e656c5f6c6966656379636c655f70726f76696465725f7072696d697469766573_7468726561645f696e74657272757074 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> (unit -> unit) option) =
        fun a0 -> (fun (record : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) -> record.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.interrupt)

      (* native kernel_lifecycle_provider_primitives.find_waiters *)
      let soma_native_6b65726e656c5f6c6966656379636c655f70726f76696465725f7072696d697469766573_66696e645f77616974657273 : (unit) -> ((Uint63.t, (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread * (unit) Lwt.u) list) Soma_effect.table -> Uint63.t -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread * (unit) Lwt.u) list option) =
        fun a0 -> Hashtbl.find_opt

      (* native kernel_lifecycle_provider_primitives.pid *)
      let soma_native_6b65726e656c5f6c6966656379636c655f70726f76696465725f7072696d697469766573_706964 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Uint63.t) =
        fun a0 -> Kernel_process.read_pid

      (* native kernel_lifecycle_provider_primitives.ppid *)
      let soma_native_6b65726e656c5f6c6966656379636c655f70726f76696465725f7072696d697469766573_70706964 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Uint63.t) =
        fun a0 -> Kernel_process.read_ppid

      (* native kernel_lifecycle_provider_primitives.wake *)
      let soma_native_6b65726e656c5f6c6966656379636c655f70726f76696465725f7072696d697469766573_77616b65 : (unit) -> ((unit) Lwt.u -> unit -> unit) =
        fun a0 -> Lwt.wakeup_later

      (* native kernel_lifecycle_provider_primitives.vfork *)
      let soma_native_6b65726e656c5f6c6966656379636c655f70726f76696465725f7072696d697469766573_76666f726b : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> (unit) Lwt.u option) =
        fun a0 -> Kernel_process.read_vfork_waiter

      (* native kernel_lifecycle_provider_primitives.iterate_fds *)
      let soma_native_6b65726e656c5f6c6966656379636c655f70726f76696465725f7072696d697469766573_697465726174655f666473 : (unit) -> ((Uint63.t -> Kernel_objects.Layout.fd -> unit) -> (Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table -> unit) =
        fun a0 -> Hashtbl.iter

      (* native kernel_lifecycle_provider_primitives.write_alive *)
      let soma_native_6b65726e656c5f6c6966656379636c655f70726f76696465725f7072696d697469766573_77726974655f616c697665 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> bool -> unit) =
        fun a0 -> (fun (record : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) value -> record.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.alive <- value)

      (* native kernel_lifecycle_provider_primitives.write_state *)
      let soma_native_6b65726e656c5f6c6966656379636c655f70726f76696465725f7072696d697469766573_77726974655f7374617465 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> unit) =
        fun a0 -> (fun (record : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) value -> record.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.process_state <- value)

      (* native kernel_lifecycle_provider_primitives.with_parent *)
      let soma_native_6b65726e656c5f6c6966656379636c655f70726f76696465725f7072696d697469766573_776974685f706172656e74 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Uint63.t -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> Kernel_process.with_ppid

      (* native kernel_lifecycle_provider_primitives.with_status *)
      let soma_native_6b65726e656c5f6c6966656379636c655f70726f76696465725f7072696d697469766573_776974685f737461747573 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Uint63.t option -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> Kernel_process.with_status

      (* native kernel_lifecycle_provider_primitives.descriptor_object *)
      let soma_native_6b65726e656c5f6c6966656379636c655f70726f76696465725f7072696d697469766573_64657363726970746f725f6f626a656374 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.fd -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj) =
        fun a0 -> (fun (record : Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.fd) -> record.Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj)

      (* native kernel_lifecycle_provider_primitives.make_proc_view *)
      let soma_native_6b65726e656c5f6c6966656379636c655f70726f76696465725f7072696d697469766573_6d616b655f70726f635f76696577 : (unit) -> (Uint63.t -> Uint63.t -> Uint63.t option -> (unit) Lwt.u option -> ((unit) Lwt.u) Kernel_lifecycle.process_view) =
        fun a0 -> (fun p0 p1 p2 p3 -> ({ Kernel_lifecycle.lifecycle_pid = p0; Kernel_lifecycle.lifecycle_ppid = p1; Kernel_lifecycle.lifecycle_status = p2; Kernel_lifecycle.lifecycle_vfork = p3 } : ((unit) Lwt.u) Kernel_lifecycle.process_view))

      (* native kernel_lifecycle_provider_primitives.store_waiters *)
      let soma_native_6b65726e656c5f6c6966656379636c655f70726f76696465725f7072696d697469766573_73746f72655f77616974657273 : (unit) -> ((Uint63.t, (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread * (unit) Lwt.u) list) Soma_effect.table -> Uint63.t -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread * (unit) Lwt.u) list -> unit) =
        fun a0 -> Hashtbl.replace

      (* native kernel_lifecycle_provider_primitives.read_pid_cell *)
      let soma_native_6b65726e656c5f6c6966656379636c655f70726f76696465725f7072696d697469766573_726561645f7069645f63656c6c : (unit) -> (Uint63.t Soma_handles.reference -> Uint63.t) =
        fun a0 -> Stdlib.( ! )

      (* native kernel_lifecycle_provider_primitives.borrow *)
      let soma_native_6b65726e656c5f6c6966656379636c655f70726f76696465725f7072696d697469766573_626f72726f77 : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, unit) Soma_effect.callback -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> unit) =
        fun a0 -> Fun.id

      (* native kernel_lifecycle_provider_primitives.iterate_processes *)
      let soma_native_6b65726e656c5f6c6966656379636c655f70726f76696465725f7072696d697469766573_697465726174655f70726f636573736573 : (unit) -> ((Uint63.t -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> unit) -> (Uint63.t, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) Soma_effect.table -> unit) =
        fun a0 -> Hashtbl.iter

      (* native kernel_lifecycle_provider_primitives.status *)
      let soma_native_6b65726e656c5f6c6966656379636c655f70726f76696465725f7072696d697469766573_737461747573 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Uint63.t option) =
        fun a0 -> Kernel_process.read_status

      (* native kernel_lifecycle_provider_primitives.window *)
      let soma_native_6b65726e656c5f6c6966656379636c655f70726f76696465725f7072696d697469766573_77696e646f77 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Guest.space option) =
        fun a0 -> Kernel_process.read_guest_window

      (* native kernel_lifecycle_provider_primitives.raw_descriptor *)
      let soma_native_6b65726e656c5f6c6966656379636c655f70726f76696465725f7072696d697469766573_7261775f64657363726970746f72 : (unit) -> (Kernel_objects.Layout.fd -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.fd) =
        fun a0 -> Fun.id

      (* native kernel_lifecycle_provider_primitives.clear_fds *)
      let soma_native_6b65726e656c5f6c6966656379636c655f70726f76696465725f7072696d697469766573_636c6561725f666473 : (unit) -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table -> unit) =
        fun a0 -> Hashtbl.reset

      (* native kernel_lifecycle_provider_primitives.write_pending *)
      let soma_native_6b65726e656c5f6c6966656379636c655f70726f76696465725f7072696d697469766573_77726974655f70656e64696e67 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Uint63.t list -> unit) =
        fun a0 -> (fun (record : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) value -> record.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.pending <- value)

      (* native kernel_lifecycle_provider_primitives.write32 *)
      let soma_native_6b65726e656c5f6c6966656379636c655f70726f76696465725f7072696d697469766573_77726974653332 : (unit) -> (Uint63.t -> Uint63.t -> unit) =
        fun a0 -> Guest.set_u32

      (* native kernel_lifecycle_provider_primitives.make_effects *)
      let soma_native_6b65726e656c5f6c6966656379636c655f70726f76696465725f7072696d697469766573_6d616b655f65666665637473 : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> ((unit) Lwt.u) Kernel_lifecycle.process_view) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, unit -> unit) Kernel_lifecycle.thread_view) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread list) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread list -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> bool -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Uint63.t list -> unit) -> ((unit -> unit) -> unit) -> (Uint63.t -> Uint63.t) -> (Uint63.t -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread * (unit) Lwt.u) list option) -> (Uint63.t -> unit) -> (Uint63.t -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread * (unit) Lwt.u) list -> unit) -> ((unit) Lwt.u -> unit) -> (Uint63.t -> Uint63.t -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (unit, unit) Soma_effect.callback -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, unit) Soma_effect.callback -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> unit) -> (unit -> Uint63.t) -> (Uint63.t -> unit) -> (Uint63.t -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc option) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> string option) -> (unit -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, unit -> unit) Kernel_lifecycle.effects) =
        fun a0 -> Kernel_lifecycle.build_effects

      (* native kernel_lifecycle_provider_primitives.thread_pending *)
      let soma_native_6b65726e656c5f6c6966656379636c655f70726f76696465725f7072696d697469766573_7468726561645f70656e64696e67 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Uint63.t list) =
        fun a0 -> (fun (record : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) -> record.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.pending)

      (* native kernel_lifecycle_provider_primitives.thread_list *)
      let soma_native_6b65726e656c5f6c6966656379636c655f70726f76696465725f7072696d697469766573_7468726561645f6c697374 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread list) =
        fun a0 -> Kernel_process.read_threads

      (* native kernel_lifecycle_provider_primitives.thread_mask *)
      let soma_native_6b65726e656c5f6c6966656379636c655f70726f76696465725f7072696d697469766573_7468726561645f6d61736b : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Uint63.t) =
        fun a0 -> (fun (record : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) -> record.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.sigmask)

      (* native kernel_lifecycle_provider_primitives.remove_waiters *)
      let soma_native_6b65726e656c5f6c6966656379636c655f70726f76696465725f7072696d697469766573_72656d6f76655f77616974657273 : (unit) -> ((Uint63.t, (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread * (unit) Lwt.u) list) Soma_effect.table -> Uint63.t -> unit) =
        fun a0 -> Hashtbl.remove

      (* native kernel_lifecycle_provider_primitives.thread_process *)
      let soma_native_6b65726e656c5f6c6966656379636c655f70726f76696465725f7072696d697469766573_7468726561645f70726f63657373 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) =
        fun a0 -> (fun (record : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) -> record.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc)

      (* native kernel_lifecycle_provider_primitives.make_thread_view *)
      let soma_native_6b65726e656c5f6c6966656379636c655f70726f76696465725f7072696d697469766573_6d616b655f7468726561645f76696577 : (unit) -> (bool -> Uint63.t -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> Uint63.t list -> (unit -> unit) option -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, unit -> unit) Kernel_lifecycle.thread_view) =
        fun a0 -> (fun p0 p1 p2 p3 p4 p5 -> ({ Kernel_lifecycle.lifecycle_alive = p0; Kernel_lifecycle.lifecycle_clear_tid = p1; Kernel_lifecycle.lifecycle_owner = p2; Kernel_lifecycle.lifecycle_mask = p3; Kernel_lifecycle.lifecycle_pending = p4; Kernel_lifecycle.lifecycle_interrupt = p5 } : (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, unit -> unit) Kernel_lifecycle.thread_view))

      (* native kernel_creation_provider_primitives.current_state *)
      let soma_native_6b65726e656c5f6372656174696f6e5f70726f76696465725f7072696d697469766573_63757272656e745f7374617465 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> (fun (record : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) -> record.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.process_state)

      (* native kernel_creation_provider_primitives.assemble_thread *)
      let soma_native_6b65726e656c5f6372656174696f6e5f70726f76696465725f7072696d697469766573_617373656d626c655f746872656164 : (unit) -> ((Uint63.t -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Guest.ctx -> Uint63.t -> bool -> Uint63.t -> (Uint63.t * Uint63.t * Uint63.t) -> Uint63.t list -> (unit -> unit) option -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) -> (Uint63.t * Uint63.t * Uint63.t) -> Kernel_creation.thread_defaults -> Uint63.t -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Guest.ctx -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) =
        fun a0 -> Kernel_creation.native_thread

      (* native kernel_creation_provider_primitives.register_process *)
      let soma_native_6b65726e656c5f6372656174696f6e5f70726f76696465725f7072696d697469766573_72656769737465725f70726f63657373 : (unit) -> ((Uint63.t, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) Soma_effect.table -> Uint63.t -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> unit) =
        fun a0 -> Hashtbl.replace

      (* native kernel_creation_provider_primitives.thread_record *)
      let soma_native_6b65726e656c5f6372656174696f6e5f70726f76696465725f7072696d697469766573_7468726561645f7265636f7264 : (unit) -> (Uint63.t -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Guest.ctx -> Uint63.t -> bool -> Uint63.t -> (Uint63.t * Uint63.t * Uint63.t) -> Uint63.t list -> (unit -> unit) option -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) =
        fun a0 -> (fun p0 p1 p2 p3 p4 p5 p6 p7 p8 -> ({ Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.tid = p0; Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc = p1; Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.ctx = p2; Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.clear_tid = p3; Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.alive = p4; Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.sigmask = p5; Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.altstack = p6; Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.pending = p7; Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.interrupt = p8 } : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread))

      (* native kernel_creation_provider_primitives.label_thread *)
      let soma_native_6b65726e656c5f6372656174696f6e5f70726f76696465725f7072696d697469766573_6c6162656c5f746872656164 : (Uint63.t option -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Guest.ctx -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) -> (Soma_callable_88a05a20cd31c24b0a2a360b836945327f4c52e3b1b0586468409b17b620ba82.t) =
        fun a0 -> (fun ?tid:value0 value1 value2 -> a0 value0 value1 value2)

      (* native kernel_creation_provider_primitives.get_threads *)
      let soma_native_6b65726e656c5f6372656174696f6e5f70726f76696465725f7072696d697469766573_6765745f74687265616473 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread list) =
        fun a0 -> Kernel_process.read_threads

      (* native kernel_creation_provider_primitives.with_threads *)
      let soma_native_6b65726e656c5f6372656174696f6e5f70726f76696465725f7072696d697469766573_776974685f74687265616473 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread list -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> Kernel_process.with_threads

      (* native kernel_creation_provider_primitives.label_process *)
      let soma_native_6b65726e656c5f6372656174696f6e5f70726f76696465725f7072696d697469766573_6c6162656c5f70726f63657373 : (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc option -> unit -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) -> (Soma_callable_8e0c493882d71bb726a384b7d6bbc11a8870e4f58c5d394b0800599d4804aa00.t) =
        fun a0 -> (fun ?parent:value0 value1 -> a0 value0 value1)

      (* native kernel_creation_provider_primitives.default_stack *)
      let soma_native_6b65726e656c5f6372656174696f6e5f70726f76696465725f7072696d697469766573_64656661756c745f737461636b : (unit) -> (Kernel_creation.thread_defaults -> (Uint63.t * Uint63.t * Uint63.t)) =
        fun a0 -> Kernel_creation.default_stack

      (* native kernel_creation_provider_primitives.put_cell *)
      let soma_native_6b65726e656c5f6372656174696f6e5f70726f76696465725f7072696d697469766573_7075745f63656c6c : (unit) -> (Uint63.t Soma_handles.reference -> Uint63.t -> unit) =
        fun a0 -> Stdlib.( := )

      (* native kernel_creation_provider_primitives.create_process *)
      let soma_native_6b65726e656c5f6372656174696f6e5f70726f76696465725f7072696d697469766573_6372656174655f70726f63657373 : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state, (Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, (Uint63.t, string) Soma_effect.table, Guest.ctx) Kernel_creation.effects -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc option -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) =
        fun a0 -> Kernel_creation.process

      (* native kernel_creation_provider_primitives.read_cell *)
      let soma_native_6b65726e656c5f6372656174696f6e5f70726f76696465725f7072696d697469766573_726561645f63656c6c : (unit) -> (Uint63.t Soma_handles.reference -> Uint63.t) =
        fun a0 -> Stdlib.( ! )

      (* native kernel_creation_provider_primitives.thread_defaults *)
      let soma_native_6b65726e656c5f6372656174696f6e5f70726f76696465725f7072696d697469766573_7468726561645f64656661756c7473 : (unit) -> (Kernel_creation.thread_defaults) =
        fun a0 -> Kernel_creation.defaults

      (* native kernel_creation_provider_primitives.publish_state *)
      let soma_native_6b65726e656c5f6372656174696f6e5f70726f76696465725f7072696d697469766573_7075626c6973685f7374617465 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> unit) =
        fun a0 -> (fun (record : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) value -> record.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.process_state <- value)

      (* native kernel_creation_provider_primitives.next_identifier *)
      let soma_native_6b65726e656c5f6372656174696f6e5f70726f76696465725f7072696d697469766573_6e6578745f6964656e746966696572 : (unit) -> (Uint63.t -> Uint63.t) =
        fun a0 -> Kernel_process.next_identifier

      (* native kernel_creation_provider_primitives.initial *)
      let soma_native_6b65726e656c5f6372656174696f6e5f70726f76696465725f7072696d697469766573_696e697469616c : (unit) -> (Uint63.t -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state option -> (Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table -> (Uint63.t, string) Soma_effect.table -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> Kernel_process.initial

      (* native kernel_creation_provider_primitives.process_record *)
      let soma_native_6b65726e656c5f6372656174696f6e5f70726f76696465725f7072696d697469766573_70726f636573735f7265636f7264 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) =
        fun a0 -> (fun p0 -> ({ Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.process_state = p0 } : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc))

      (* native kernel_creation_provider_primitives.create_thread *)
      let soma_native_6b65726e656c5f6372656174696f6e5f70726f76696465725f7072696d697469766573_6372656174655f746872656164 : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state, (Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, (Uint63.t, string) Soma_effect.table, Guest.ctx) Kernel_creation.effects -> Uint63.t option -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Guest.ctx -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) =
        fun a0 -> Kernel_creation.thread

      (* native kernel_creation_provider_primitives.assemble *)
      let soma_native_6b65726e656c5f6372656174696f6e5f70726f76696465725f7072696d697469766573_617373656d626c65 : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> unit) -> (unit -> Uint63.t) -> (Uint63.t -> unit) -> (Uint63.t -> Uint63.t) -> (Uint63.t -> (Uint63.t, string) Soma_effect.table) -> (Uint63.t -> (Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table) -> (Uint63.t -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state option -> (Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table -> (Uint63.t, string) Soma_effect.table -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) -> (Uint63.t -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> unit) -> (Kernel_creation.thread_defaults -> Uint63.t -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Guest.ctx -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread list) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread list -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state, (Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, (Uint63.t, string) Soma_effect.table, Guest.ctx) Kernel_creation.effects) =
        fun a0 -> Kernel_creation.make_live_effects

    end
    (* Generated from soma/kernel_lifecycle_root.soma and its checked .exp; do not edit. *)

    type __ = Obj.t


    let __soma_brand_unit0 = object end


    let __soma_brand_bool = object end


    let __soma_brand_nat = object end


    let __soma_brand_option = object end


    let __soma_brand_prod = object end


    let __soma_brand_list = object end


    let __soma_brand_promise = object end


    let __soma_brand_deferred = object end


    let __soma_brand_reference = object end


    let __soma_brand_exception_value = object end


    let __soma_brand_ascii = object end


    let __soma_brand_string = object end


    let __soma_brand_callback = object end


    let __soma_brand_vector = object end


    let __soma_brand_text_buffer = object end


    let __soma_brand_table = object end


    let __soma_brand_triple = object end


    let __soma_brand_progress = object end


    let __soma_brand_program = object end
    let __soma_brand_entry = object end

    type guest_space = Guest.space

    type guest_context = Guest.ctx

    type descriptor = Kernel_objects.Layout.fd

    type 't wakeup = 't Lwt.u

    type ('d, 't, 'w, 'g, 'h, 's) process_state =
      ('d, 't, 'w, 'g, 'h, 's) Kernel_process.process_state

    type proc =
      Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc

    type hvm =
      Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm

    type thread =
      Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread

    type obj =
      Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj

    type ('p, 't, 'w, 'i) effects = ('p, 't, 'w, 'i) Kernel_lifecycle.effects

    type ('p, 't, 's, 'f, 'h, 'c) effects0 =
      ('p, 't, 's, 'f, 'h, 'c) Kernel_creation.effects

    type labelled_process =
      Soma_callable_8e0c493882d71bb726a384b7d6bbc11a8870e4f58c5d394b0800599d4804aa00.t

    type labelled_thread =
      Soma_callable_88a05a20cd31c24b0a2a360b836945327f4c52e3b1b0586468409b17b620ba82.t

    type futex_entry_signature =
      unit -> (Uint63.t, (thread * unit wakeup) list) Soma_effect.table

    (** val futex_entry : (unit, futex_entry_signature) Soma_effect.callback **)

    let futex_entry = Kernel_lifecycle_root_bindings.soma_native_6b65726e656c5f6c6966656379636c655f726f6f745f7072696d697469766573_66757465785f656e747279

    type lifecycle_entry_signature =
      (Uint63.t, (thread * unit wakeup) list) Soma_effect.table -> (Uint63.t,
      proc) Soma_effect.table -> Uint63.t wakeup -> Uint63.t
      Soma_handles.reference -> (Uint63.t -> Uint63.t) -> (guest_space option ->
      (unit, unit) Soma_effect.callback -> unit) -> (obj -> unit) -> (proc ->
      unit) -> (proc -> unit) -> (proc -> unit) -> (unit -> unit) -> (proc,
      thread, unit wakeup, unit -> unit) effects

    (** val lifecycle_entry :
        (unit, lifecycle_entry_signature) Soma_effect.callback **)

    let lifecycle_entry = Kernel_lifecycle_root_bindings.soma_native_6b65726e656c5f6c6966656379636c655f726f6f745f7072696d697469766573_6c6966656379636c655f656e747279

    type creation_value_signature =
      (Uint63.t, Uint63.t, Uint63.t) Soma_effect.triple * (Uint63.t
      Soma_handles.reference -> (Uint63.t, proc) Soma_effect.table -> (Uint63.t
      -> (Uint63.t, string) Soma_effect.table) -> (Uint63.t -> (Uint63.t,
      descriptor) Soma_effect.table) -> (proc, thread, ((Uint63.t, descriptor)
      Soma_effect.table, thread, unit wakeup, guest_space, hvm, (Uint63.t,
      string) Soma_effect.table) process_state, (Uint63.t, descriptor)
      Soma_effect.table, (Uint63.t, string) Soma_effect.table, guest_context)
      effects0)

    (** val creation_value :
        (unit, creation_value_signature) Soma_effect.callback **)

    let creation_value = Kernel_lifecycle_root_bindings.soma_native_6b65726e656c5f6c6966656379636c655f726f6f745f7072696d697469766573_6372656174696f6e5f76616c7565

    type operations_entry_signature =
      (proc, thread, ((Uint63.t, descriptor) Soma_effect.table, thread, unit
      wakeup, guest_space, hvm, (Uint63.t, string) Soma_effect.table)
      process_state, (Uint63.t, descriptor) Soma_effect.table, (Uint63.t, string)
      Soma_effect.table, guest_context) effects0 ->
      labelled_process * labelled_thread

    (** val operations_entry :
        (unit, operations_entry_signature) Soma_effect.callback **)

    let operations_entry = Kernel_lifecycle_root_bindings.soma_native_6b65726e656c5f6c6966656379636c655f726f6f745f7072696d697469766573_6f7065726174696f6e735f656e747279

    type lifecycle_type = (proc, thread, unit wakeup, unit -> unit) effects

    (** val wake_entry :
        (unit, lifecycle_type -> Uint63.t -> Uint63.t -> Uint63.t)
        Soma_effect.callback **)

    let wake_entry = Kernel_lifecycle_root_bindings.soma_native_6b65726e656c5f6c6966656379636c655f726f6f745f7072696d697469766573_77616b655f656e747279

    (** val thread_entry :
        (unit, lifecycle_type -> (thread -> thread -> bool) -> thread -> unit)
        Soma_effect.callback **)

    let thread_entry = Kernel_lifecycle_root_bindings.soma_native_6b65726e656c5f6c6966656379636c655f726f6f745f7072696d697469766573_7468726561645f656e747279

    (** val vfork_entry :
        (unit, lifecycle_type -> proc -> unit) Soma_effect.callback **)

    let vfork_entry = Kernel_lifecycle_root_bindings.soma_native_6b65726e656c5f6c6966656379636c655f726f6f745f7072696d697469766573_76666f726b5f656e747279

    (** val exit_entry :
        (unit, lifecycle_type -> (thread -> thread -> bool) -> proc -> Uint63.t
        -> unit) Soma_effect.callback **)

    let exit_entry = Kernel_lifecycle_root_bindings.soma_native_6b65726e656c5f6c6966656379636c655f726f6f745f7072696d697469766573_657869745f656e747279

    type procs_type = (Uint63.t, proc) Soma_effect.table

    (** val procs : (unit, procs_type) Soma_effect.callback **)

    let procs = Kernel_lifecycle_root_bindings.soma_native_6b65726e656c5f6c6966656379636c655f726f6f745f7072696d697469766573_70726f6373

    type init_exit_type = Uint63.t wakeup

    (** val init_exit : (unit, init_exit_type) Soma_effect.callback **)

    let init_exit = Kernel_lifecycle_root_bindings.soma_native_6b65726e656c5f6c6966656379636c655f726f6f745f7072696d697469766573_696e69745f65786974

    type init_pid_type = Uint63.t Soma_handles.reference

    (** val init_pid : (unit, init_pid_type) Soma_effect.callback **)

    let init_pid = Kernel_lifecycle_root_bindings.soma_native_6b65726e656c5f6c6966656379636c655f726f6f745f7072696d697469766573_696e69745f706964

    type translate_type = Uint63.t -> Uint63.t

    (** val translate : (unit, translate_type) Soma_effect.callback **)

    let translate = Kernel_lifecycle_root_bindings.soma_native_6b65726e656c5f6c6966656379636c655f726f6f745f7072696d697469766573_7472616e736c617465

    type scope_type =
      guest_space option -> (unit, unit) Soma_effect.callback -> unit

    (** val scope : (unit, scope_type) Soma_effect.callback **)

    let scope = Kernel_lifecycle_root_bindings.soma_native_6b65726e656c5f6c6966656379636c655f726f6f745f7072696d697469766573_73636f7065

    type close_type = obj -> unit

    (** val close : (unit, close_type) Soma_effect.callback **)

    let close = Kernel_lifecycle_root_bindings.soma_native_6b65726e656c5f6c6966656379636c655f726f6f745f7072696d697469766573_636c6f7365

    type release_type = proc -> unit

    (** val release : (unit, release_type) Soma_effect.callback **)

    let release = Kernel_lifecycle_root_bindings.soma_native_6b65726e656c5f6c6966656379636c655f726f6f745f7072696d697469766573_72656c65617365

    type leave_type = proc -> unit

    (** val leave : (unit, leave_type) Soma_effect.callback **)

    let leave = Kernel_lifecycle_root_bindings.soma_native_6b65726e656c5f6c6966656379636c655f726f6f745f7072696d697469766573_6c65617665

    type drop_type = proc -> unit

    (** val drop : (unit, drop_type) Soma_effect.callback **)

    let drop = Kernel_lifecycle_root_bindings.soma_native_6b65726e656c5f6c6966656379636c655f726f6f745f7072696d697469766573_64726f70

    type notify_type = unit -> unit

    (** val notify : (unit, notify_type) Soma_effect.callback **)

    let notify = Kernel_lifecycle_root_bindings.soma_native_6b65726e656c5f6c6966656379636c655f726f6f745f7072696d697469766573_6e6f74696679

    type counter_type = Uint63.t Soma_handles.reference

    (** val counter : (unit, counter_type) Soma_effect.callback **)

    let counter = Kernel_lifecycle_root_bindings.soma_native_6b65726e656c5f6c6966656379636c655f726f6f745f7072696d697469766573_636f756e746572

    type signals_type = Uint63.t -> (Uint63.t, string) Soma_effect.table

    (** val signals : (unit, signals_type) Soma_effect.callback **)

    let signals = Kernel_lifecycle_root_bindings.soma_native_6b65726e656c5f6c6966656379636c655f726f6f745f7072696d697469766573_7369676e616c73

    type descriptors_type = Uint63.t -> (Uint63.t, descriptor) Soma_effect.table

    (** val descriptors : (unit, descriptors_type) Soma_effect.callback **)

    let descriptors = Kernel_lifecycle_root_bindings.soma_native_6b65726e656c5f6c6966656379636c655f726f6f745f7072696d697469766573_64657363726970746f7273

    (** val thread_equal :
        (unit, thread -> thread -> bool) Soma_effect.callback **)

    let thread_equal = Kernel_lifecycle_root_bindings.soma_native_6b65726e656c5f6c6966656379636c655f726f6f745f7072696d697469766573_7468726561645f657175616c

    (** val process_equal :
        (unit, thread -> thread -> bool) Soma_effect.callback **)

    let process_equal = Kernel_lifecycle_root_bindings.soma_native_6b65726e656c5f6c6966656379636c655f726f6f745f7072696d697469766573_70726f636573735f657175616c

    (** val body :
        ((Uint63.t, (thread * unit wakeup) list) Soma_effect.table * ((proc,
        thread, unit wakeup, unit -> unit) effects * ((Uint63.t -> Uint63.t ->
        Uint63.t) * ((thread -> unit) * ((proc -> unit) * ((proc -> Uint63.t ->
        unit) * ((Uint63.t, Uint63.t, Uint63.t) Soma_effect.triple * ((Uint63.t
        Soma_handles.reference -> (Uint63.t, proc) Soma_effect.table -> (Uint63.t
        -> (Uint63.t, string) Soma_effect.table) -> (Uint63.t -> (Uint63.t,
        descriptor) Soma_effect.table) -> (proc, thread, ((Uint63.t, descriptor)
        Soma_effect.table, thread, unit wakeup, guest_space, hvm, (Uint63.t,
        string) Soma_effect.table) process_state, (Uint63.t, descriptor)
        Soma_effect.table, (Uint63.t, string) Soma_effect.table, guest_context)
        effects0) * ((proc, thread, ((Uint63.t, descriptor) Soma_effect.table,
        thread, unit wakeup, guest_space, hvm, (Uint63.t, string)
        Soma_effect.table) process_state, (Uint63.t, descriptor)
        Soma_effect.table, (Uint63.t, string) Soma_effect.table, guest_context)
        effects0 * (labelled_process * labelled_thread)))))))))) Soma_effect.entry **)

    let body =
      Soma_effect.export (Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic futex_entry), (Obj.magic ()))), (fun futex_entry0 ->
        Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic lifecycle_entry), (Obj.magic ()))), (fun lifecycle_entry0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic creation_value),
        (Obj.magic ()))), (fun creation_value0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic operations_entry),
        (Obj.magic ()))), (fun operations_entry0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic wake_entry), (Obj.magic ()))),
        (fun wake_entry0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic thread_entry), (Obj.magic ()))), (fun thread_entry0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic vfork_entry),
        (Obj.magic ()))), (fun vfork_entry0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic exit_entry), (Obj.magic ()))),
        (fun exit_entry0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic procs), (Obj.magic ()))), (fun procs0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic init_exit), (Obj.magic ()))),
        (fun init_exit0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic init_pid), (Obj.magic ()))), (fun init_pid0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic translate),
        (Obj.magic ()))), (fun translate0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic scope), (Obj.magic ()))),
        (fun scope0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic close), (Obj.magic ()))), (fun close0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic release), (Obj.magic ()))),
        (fun release0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic leave), (Obj.magic ()))), (fun leave0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic drop), (Obj.magic ()))),
        (fun drop0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic notify), (Obj.magic ()))), (fun notify0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic counter), (Obj.magic ()))),
        (fun counter0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic signals), (Obj.magic ()))), (fun signals0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic descriptors), (Obj.magic ()))),
        (fun descriptors0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic thread_equal), (Obj.magic ()))), (fun thread_equal0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic process_equal),
        (Obj.magic ()))), (fun process_equal0 ->
        let futexes = Obj.magic futex_entry0 () in
        let lifecycle =
          Obj.magic lifecycle_entry0 futexes procs0 init_exit0 init_pid0
            translate0 scope0 close0 release0 leave0 drop0 notify0
        in
        let wake = Obj.magic wake_entry0 lifecycle in
        let thread0 = Obj.magic thread_entry0 lifecycle thread_equal0 in
        let vfork = Obj.magic vfork_entry0 lifecycle in
        let exit = Obj.magic exit_entry0 lifecycle process_equal0 in
        let (stack, factory) = Obj.magic creation_value0 in
        let creation = factory counter0 procs0 signals0 descriptors0 in
        let operations = Obj.magic operations_entry0 creation in
        Soma_effect.return (futexes, (lifecycle, (wake, (thread0, (vfork, (exit,
        (stack, ((Obj.magic factory), (creation, operations))))))))))))))))))))))))))))))))))))))))))))))))))))))))

    (** val soma_main :
        unit -> ((Uint63.t, (thread * unit wakeup) list)
        Soma_effect.table * ((proc, thread, unit wakeup, unit -> unit)
        effects * ((Uint63.t -> Uint63.t -> Uint63.t) * ((thread ->
        unit) * ((proc -> unit) * ((proc -> Uint63.t -> unit) * ((Uint63.t,
        Uint63.t, Uint63.t) Soma_effect.triple * ((Uint63.t
        Soma_handles.reference -> (Uint63.t, proc) Soma_effect.table -> (Uint63.t
        -> (Uint63.t, string) Soma_effect.table) -> (Uint63.t -> (Uint63.t,
        descriptor) Soma_effect.table) -> (proc, thread, ((Uint63.t, descriptor)
        Soma_effect.table, thread, unit wakeup, guest_space, hvm, (Uint63.t,
        string) Soma_effect.table) process_state, (Uint63.t, descriptor)
        Soma_effect.table, (Uint63.t, string) Soma_effect.table, guest_context)
        effects0) * ((proc, thread, ((Uint63.t, descriptor) Soma_effect.table,
        thread, unit wakeup, guest_space, hvm, (Uint63.t, string)
        Soma_effect.table) process_state, (Uint63.t, descriptor)
        Soma_effect.table, (Uint63.t, string) Soma_effect.table, guest_context)
        effects0 * (labelled_process * labelled_thread)))))))))) Soma_effect.entry **)

    let soma_main _ =
      body

  end in
  Checked.body
(* END SOMA GENERATED KERNEL LIFECYCLE ASSEMBLY *)

(* ---------------- exec ---------------- *)

let builtin_of_node = Kernel_exec_provider.builtin_of_node

module Exec = Kernel_exec
module Exec_runtime = Kernel_exec
let exec_search_effects =
  Kernel_exec_provider.search_effects (fun cwd path -> Vfs.lookup ~cwd path) Vfs.normalize
let find_exec p env path = Exec_runtime.find_exec_native exec_search_effects p env path

let spawn_thread_ref = Kernel_runtime_slots.spawn_slot ()

let do_execve_ref = Kernel_runtime_slots.exec_slot (-enosys)

(* The dummy shell's [spawn] hook for process [p]: run argv.(0), when it is
   an ELF in the guest's filesystem, as a child process of [p].  Its stdout
   and stderr are pipes drained into [out] and [err] as it writes; its stdin
   is the given input (then end of file) or, when the shell has none of its
   own to give, [p]'s fd 0, as a real shell's child inherits it.  The answer
   is its exit status, or None for a name that is not such a program. *)
module Program = Kernel_program
module Program_runtime = Kernel_program
(* BEGIN SOMA GENERATED KERNEL PROGRAM ASSEMBLY *)
let (program_effects, (spawn_program, (run_program, run_builtin))) =
  let module Checked : sig
    (* Generated from soma/kernel_program_root.soma and its checked .exp; do not edit. *)

    type __ = Obj.t


    val __soma_brand_unit0 : < >


    val __soma_brand_bool : < >


    val __soma_brand_nat : < >


    val __soma_brand_option : < >


    val __soma_brand_prod : < >


    val __soma_brand_list : < >


    val __soma_brand_promise : < >


    val __soma_brand_deferred : < >


    val __soma_brand_reference : < >


    val __soma_brand_exception_value : < >


    val __soma_brand_ascii : < >


    val __soma_brand_string : < >


    val __soma_brand_callback : < >


    val __soma_brand_vector : < >


    val __soma_brand_text_buffer : < >


    val __soma_brand_table : < >


    val __soma_brand_triple : < >


    val __soma_brand_progress : < >


    val __soma_brand_program : < >
    val __soma_brand_entry : < >

    type guest_context = Guest.ctx

    type descriptor = Kernel_objects.Layout.fd

    type proc =
      Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc

    type thread =
      Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread

    type terminal = Tty.t

    type pipe =
      Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe

    type obj =
      Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj

    type okind =
      Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind

    type node =
      Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node

    type action =
      Soma_callable_e35640abdb5d3c3731c11b9cb264af8a2a48e1cf79f5a0c1f1d3a2e149909595.t

    type io =
      Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io

    type io_factory =
      Soma_callable_9385b4413fbe0e53cb1b42ed254621310217444a9b27364b5d17928c4e713866.t

    type ('p, 't, 'n, 'b, 'o, 'c, 'i, 'k, 'd, 'h) effects =
      ('p, 't, 'n, 'b, 'o, 'c, 'i, 'k, 'd, 'h) Kernel_program.NativeBindings.effects

    type run_program =
      Soma_callable_846c076692c3a7d5b8affd3331397e38d23104277b3b0f2b47814b1113752e19.t

    type process_factory =
      Soma_callable_bda84d4b2d2e6019dbbde078a48eb910e8121104b8d2dcbd1330e19eee5ecea6.t

    type thread_factory =
      Soma_callable_53f9c62e9ba4204c1abfcb2ad2e253638bfd4b533f9936b8167ccb0723f6a07b.t

    type normalize_path =
      Soma_callable_4f77bbe1bff36eaaf7c7b7ebaff2fc9602ff7330a1b5cab092fe002630ae1d16.t

    type object_factory =
      Soma_callable_f5c2df665f9a7eeca093d95cf7d5c42dd82c80958408c767c515f27402e123f4.t

    type descriptor_install =
      Soma_callable_f7a87a15cbed665a8f2deaa6f0e4ac7e40cb850bad373b40d4a1fb249d8c1a26.t

    type 'a condition = 'a Lwt_condition.t

    type connect_format =
      Soma_callable_04736b36d0ccb876d48f184bf5ee7e9e5222334334b4726c5e6308583d2c39a8.t

    type make_signature =
      (proc -> string list -> string -> (node * string) option) -> (node ->
      Uint63.t -> string Soma_handles.promise) -> (proc option -> proc) ->
      (string -> string -> string) -> (Uint63.t -> okind -> obj) -> (proc -> obj
      -> unit) -> (proc -> Uint63.t -> descriptor option) -> (obj -> unit) ->
      (unit -> guest_context) -> (proc -> Uint63.t -> guest_context -> thread) ->
      bool Soma_handles.reference -> (proc -> string list -> proc -> unit) ->
      (thread -> string -> string list -> string list -> Uint63.t
      Soma_handles.promise) Soma_handles.reference -> (proc -> Uint63.t -> unit)
      -> (Uint63.t, proc) Soma_effect.table -> (thread -> unit)
      Soma_handles.reference -> (unit -> unit) -> (unit -> unit
      Soma_handles.promise) -> (thread -> obj -> string -> Uint63.t
      Soma_handles.promise) -> (proc -> (string, ((string * string) list, (string
      list, ((unit -> string Soma_handles.promise) option, (string -> unit
      Soma_handles.promise, (string -> unit Soma_handles.promise, Uint63.t option
      Soma_handles.promise) Soma_effect.callback) Soma_effect.callback)
      Soma_effect.callback) Soma_effect.callback) Soma_effect.callback)
      Soma_effect.callback -> (Uint63.t, (Uint63.t, string Soma_handles.promise)
      Soma_effect.callback) Soma_effect.callback -> (Uint63.t, (string, unit
      Soma_handles.promise) Soma_effect.callback) Soma_effect.callback ->
      (string * string) list -> io) -> (proc -> string -> Uint63.t -> unit) ->
      (proc, thread, node, pipe, obj, guest_context, unit -> string
      Soma_handles.promise, string -> unit Soma_handles.promise, terminal, io)
      effects

    val make_entry : (unit, make_signature) Soma_effect.callback

    type launch_signature =
      (string -> string Soma_handles.promise) -> string -> (string -> string list
      -> string list -> (unit -> string Soma_handles.promise) -> (Uint63.t,
      string, string) Soma_effect.triple Soma_handles.promise) -> run_program

    val launch_entry : (unit, launch_signature) Soma_effect.callback

    type program_log_signature =
      ((connect_format, unit) Soma_effect.callback -> unit) -> proc -> string
      list -> proc -> unit

    val program_log_entry : (unit, program_log_signature) Soma_effect.callback

    type builtin_log_signature =
      ((connect_format, unit) Soma_effect.callback -> unit) -> proc -> string ->
      Uint63.t -> unit

    val builtin_log_entry : (unit, builtin_log_signature) Soma_effect.callback

    type make_argument_2 = proc option -> proc

    type make_argument_3 = string -> string -> string

    type make_argument_4 = Uint63.t -> okind -> obj

    type make_argument_5 = proc -> obj -> unit

    type make_argument_9 = proc -> Uint63.t -> guest_context -> thread

    type make_argument_17 = unit -> unit Soma_handles.promise

    type make_argument_19 =
      proc -> (string, ((string * string) list, (string list, ((unit -> string
      Soma_handles.promise) option, (string -> unit Soma_handles.promise, (string
      -> unit Soma_handles.promise, Uint63.t option Soma_handles.promise)
      Soma_effect.callback) Soma_effect.callback) Soma_effect.callback)
      Soma_effect.callback) Soma_effect.callback) Soma_effect.callback ->
      (Uint63.t, (Uint63.t, string Soma_handles.promise) Soma_effect.callback)
      Soma_effect.callback -> (Uint63.t, (string, unit Soma_handles.promise)
      Soma_effect.callback) Soma_effect.callback -> (string * string) list -> io

    type providers_argument_0 = process_factory

    type providers_argument_1 = normalize_path

    type providers_argument_2 = object_factory

    type providers_argument_3 = descriptor_install

    type providers_argument_4 = thread_factory

    type providers_argument_5 = unit condition

    val providers_entry :
      (unit, providers_argument_0 -> providers_argument_1 -> providers_argument_2
      -> providers_argument_3 -> providers_argument_4 -> providers_argument_5 ->
      make_argument_2 * (make_argument_3 * (make_argument_4 * (make_argument_5 * (make_argument_9 * make_argument_17)))))
      Soma_effect.callback

    type factory_argument_0 = io_factory

    type factory_argument_1 = action Soma_handles.reference

    val factory_entry :
      (unit, factory_argument_0 -> factory_argument_1 -> make_argument_19)
      Soma_effect.callback

    type process_type = process_factory

    val process_value : (unit, process_type) Soma_effect.callback

    type normalize_type = normalize_path

    val normalize_value : (unit, normalize_type) Soma_effect.callback

    type object_type = object_factory

    val object_value : (unit, object_type) Soma_effect.callback

    type install_type = descriptor_install

    val install_value : (unit, install_type) Soma_effect.callback

    type thread_type = thread_factory

    val thread_value : (unit, thread_type) Soma_effect.callback

    type changed_type = unit condition

    val changed_value : (unit, changed_type) Soma_effect.callback

    type find_type = proc -> string list -> string -> (node * string) option

    val find_value : (unit, find_type) Soma_effect.callback

    type head_type = node -> Uint63.t -> string Soma_handles.promise

    val head_value : (unit, head_type) Soma_effect.callback

    type get_fd_type = proc -> Uint63.t -> descriptor option

    val get_fd_value : (unit, get_fd_type) Soma_effect.callback

    type open_type = obj -> unit

    val open_value : (unit, open_type) Soma_effect.callback

    type context_type = unit -> guest_context

    val context_value : (unit, context_type) Soma_effect.callback

    type trace_type = bool Soma_handles.reference

    val trace_value : (unit, trace_type) Soma_effect.callback

    type exec_type =
      (thread -> string -> string list -> string list -> Uint63.t
      Soma_handles.promise) Soma_handles.reference

    val exec_value : (unit, exec_type) Soma_effect.callback

    type exit_type = proc -> Uint63.t -> unit

    val exit_value : (unit, exit_type) Soma_effect.callback

    type registry_type = (Uint63.t, proc) Soma_effect.table

    val registry_value : (unit, registry_type) Soma_effect.callback

    type spawn_type = (thread -> unit) Soma_handles.reference

    val spawn_value : (unit, spawn_type) Soma_effect.callback

    type notify_type = unit -> unit

    val notify_value : (unit, notify_type) Soma_effect.callback

    type write_type = thread -> obj -> string -> Uint63.t Soma_handles.promise

    val write_value : (unit, write_type) Soma_effect.callback

    type io_type = io_factory

    val io_value : (unit, io_type) Soma_effect.callback

    type hooks_type = action Soma_handles.reference

    val hooks_value : (unit, hooks_type) Soma_effect.callback

    type program_logger_type = (connect_format, unit) Soma_effect.callback -> unit

    val program_logger_value : (unit, program_logger_type) Soma_effect.callback

    type builtin_logger_type = (connect_format, unit) Soma_effect.callback -> unit

    val builtin_logger_value : (unit, builtin_logger_type) Soma_effect.callback

    type return_type = string -> string Soma_handles.promise

    val return_value : (unit, return_type) Soma_effect.callback

    type effects_type =
      (proc, thread, node, pipe, obj, guest_context, unit -> string
      Soma_handles.promise, string -> unit Soma_handles.promise, terminal, io)
      effects

    type ('p, 't, 'n, 'b, 'o, 'c, 'i, 'k, 'd, 'h, 'a) action0 =
      ('p, 't, 'n, 'b, 'o, 'c, 'i, 'k, 'd, 'h, 'a) Kernel_program.program_action

    val construct_spawn :
      (unit, proc -> string -> (string * string) list -> string list -> (unit ->
      string Soma_handles.promise) option -> (string -> unit
      Soma_handles.promise) -> (string -> unit Soma_handles.promise) -> (proc,
      thread, node, pipe, obj, guest_context, unit -> string
      Soma_handles.promise, string -> unit Soma_handles.promise, terminal, io,
      Uint63.t option) action0) Soma_effect.callback

    val perform_entry :
      (unit, effects_type -> (proc, thread, node, pipe, obj, guest_context, unit
      -> string Soma_handles.promise, string -> unit Soma_handles.promise,
      terminal, io, Uint63.t option) action0 -> Uint63.t option
      Soma_handles.promise) Soma_effect.callback

    val run_entry :
      (unit, effects_type -> string -> string list -> string list -> (unit ->
      string Soma_handles.promise) -> (Uint63.t, string, string)
      Soma_effect.triple Soma_handles.promise) Soma_effect.callback

    val builtin_entry :
      (unit, effects_type -> proc -> guest_context -> string -> string list ->
      string list -> unit) Soma_effect.callback

    type public_spawn =
      Soma_callable_214d9756f15d81b3177b1936fbf15ac1e390537d6e39af6aff2474676d5c250c.t

    val label_public_spawn :
      (proc -> string -> (string * string) list -> string list -> (unit -> string
      Soma_handles.promise) option -> (string -> unit Soma_handles.promise) ->
      (string -> unit Soma_handles.promise) -> Uint63.t option
      Soma_handles.promise, public_spawn) Soma_effect.callback

    val borrow_context : (unit, Uint63.t -> guest_context) Soma_effect.callback

    val body :
      ((proc, thread, node, pipe, obj, guest_context, unit -> string
      Soma_handles.promise, string -> unit Soma_handles.promise, terminal, io)
      effects * (public_spawn * (run_program * (proc -> string -> string list ->
      string list -> unit)))) Soma_effect.entry

    val soma_main :
      unit -> ((proc, thread, node, pipe, obj, guest_context, unit -> string
      Soma_handles.promise, string -> unit Soma_handles.promise, terminal, io)
      effects * (public_spawn * (run_program * (proc -> string -> string list ->
      string list -> unit)))) Soma_effect.entry

  end = struct
    module Kernel_program_root_bindings = struct
      (* Generated by Soma (toplevel/somaOcamlBindings.ml). *)
      (* Each value that a .definition declares, at its declared type. *)

      (* native vfs_storage_native.make_mem *)
      let soma_native_7666735f73746f726167655f6e6174697665_6d616b655f6d656d : ((Bytes.t) * (Uint63.t)) -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.data) =
        fun (a0, a1) -> Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.Mem { b = a0; size = a1 }

      (* native vfs_storage_native.make_error *)
      let soma_native_7666735f73746f726167655f6e6174697665_6d616b655f6572726f72 : (Uint63.t) -> (Soma_handles.exception_value) =
        fun a0 -> Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.Err a0

      (* native vfs_storage_native.raw_node *)
      let soma_native_7666735f73746f726167655f6e6174697665_7261775f6e6f6465 : (unit) -> (Uint63.t Soma_handles.reference -> Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.kind -> Uint63.t -> float -> Uint63.t -> Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node) =
        fun a0 -> (fun p0 p1 p2 p3 p4 -> ({ Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.ino = !p0; Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.kind = p1; Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.mode = p2; Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.mtime = p3; Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.nlink = p4 } : Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node))

      (* native vfs_storage_native.classify_error *)
      let soma_native_7666735f73746f726167655f6e6174697665_636c6173736966795f6572726f72 : (Soma_handles.exception_value) -> (Uint63.t option) =
        fun a0 -> match a0 with Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.Err p0 -> Some (p0) | _ -> None

      (* native vfs_storage_native.make_file *)
      let soma_native_7666735f73746f726167655f6e6174697665_6d616b655f66696c65 : (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.data) -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.kind) =
        fun a0 -> Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.File { data = a0 }

      (* native shell_io_native.build_io *)
      let soma_native_7368656c6c5f696f5f6e6174697665_6275696c645f696f : ((Uint63.t -> Uint63.t -> string Soma_handles.promise) * ((Uint63.t -> string -> unit Soma_handles.promise) * ((((string Soma_handles.reference) Shell_parser.command) Shell_state.shell_state) * ((Soma_callable_e35640abdb5d3c3731c11b9cb264af8a2a48e1cf79f5a0c1f1d3a2e149909595.t) * (((Uint63.t * Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.channel) list) * ((bool) * (Soma_callable_9d7f0cdb1310f9a6653d207012044d9cb46f23ac776d90f621297c15998cfc80.t option))))))) -> (Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io) =
        fun (a0, (a1, (a2, (a3, (a4, (a5, a6)))))) -> ({ Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.read = a0; Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.write = a1; Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.state = a2; Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.action = a3; Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.channels = a4; Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.piped = a5; Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.spawn = a6 } : Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io)

      (* native shell_io_native.initial_state *)
      let soma_native_7368656c6c5f696f5f6e6174697665_696e697469616c5f7374617465 : (unit) -> (string -> (string * string) list -> ((string Soma_handles.reference) Shell_parser.command) Shell_state.shell_state) =
        fun a0 -> Shell_state.initial

      (* native shell_io_native.label_io_factory *)
      let soma_native_7368656c6c5f696f5f6e6174697665_6c6162656c5f696f5f666163746f7279 : ((Soma_callable_9d7f0cdb1310f9a6653d207012044d9cb46f23ac776d90f621297c15998cfc80.t option, ((Uint63.t -> Uint63.t -> string Soma_handles.promise), ((Uint63.t -> string -> unit Soma_handles.promise), (string, ((string * string) list, (Soma_callable_e35640abdb5d3c3731c11b9cb264af8a2a48e1cf79f5a0c1f1d3a2e149909595.t, (unit, Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io) Soma_effect.callback) Soma_effect.callback) Soma_effect.callback) Soma_effect.callback) Soma_effect.callback) Soma_effect.callback) Soma_effect.callback) -> (Soma_callable_9385b4413fbe0e53cb1b42ed254621310217444a9b27364b5d17928c4e713866.t) =
        fun a0 -> (fun ?spawn:value0 -> let tail0 = a0 value0 in (fun ~read:value1 -> let tail1 = tail0 value1 in (fun ~write:value2 -> let tail2 = tail1 value2 in (fun ~cwd:value3 -> let tail3 = tail2 value3 in (fun ~env:value4 -> let tail4 = tail3 value4 in (fun ~action:value5 -> let tail5 = tail4 value5 in tail5))))))

      (* native kernel_runtime_logging_primitives.thread_owner *)
      let soma_native_6b65726e656c5f72756e74696d655f6c6f6767696e675f7072696d697469766573_7468726561645f6f776e6572 : (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) =
        fun a0 -> a0.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc

      (* native kernel_runtime_logging_primitives.proc_state *)
      let soma_native_6b65726e656c5f72756e74696d655f6c6f6767696e675f7072696d697469766573_70726f635f7374617465 : (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> a0.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.process_state

      (* native kernel_runtime_logging_primitives.print_result *)
      let soma_native_6b65726e656c5f72756e74696d655f6c6f6767696e675f7072696d697469766573_7072696e745f726573756c74 : ((Soma_callable_d9797b88b38862c72276d20adfa0d8a5240aa2d7749012812ace898ba2a6d1f5.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * (Uint63.t)))))))) -> (unit) =
        fun (a0, (a1, (a2, (a3, (a4, (a5, (a6, a7))))))) -> Fun.id a0 "[%d/%d] sys %d(%#x, %#x, %#x) = %d" a1 a2 a3 a4 a5 a6 a7

      (* native kernel_runtime_logging_primitives.print_signal *)
      let soma_native_6b65726e656c5f72756e74696d655f6c6f6767696e675f7072696d697469766573_7072696e745f7369676e616c : ((Soma_callable_4fbe656905574fb0df586d72305e649b87314bc840afa9315f4915a755d3afaf.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * (Uint63.t)))))) -> (unit) =
        fun (a0, (a1, (a2, (a3, (a4, a5))))) -> Fun.id a0 "[%d/%d] signal %d at pc=%#x addr=%#x" a1 a2 a3 a4 a5

      (* native kernel_runtime_logging_primitives.process_id *)
      let soma_native_6b65726e656c5f72756e74696d655f6c6f6767696e675f7072696d697469766573_70726f636573735f6964 : (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) -> (Uint63.t) =
        fun a0 -> Kernel_process.read_pid a0

      (* native kernel_runtime_logging_primitives.format_console *)
      let soma_native_6b65726e656c5f72756e74696d655f6c6f6767696e675f7072696d697469766573_666f726d61745f636f6e736f6c65 : ((string) * ((Uint63.t) * (string))) -> (string) =
        fun (a0, (a1, a2)) -> Printf.sprintf "%s[kykeon] guest killed by signal %d; see log above%s" a0 a1 a2

      (* native kernel_runtime_logging_primitives.thread_id *)
      let soma_native_6b65726e656c5f72756e74696d655f6c6f6767696e675f7072696d697469766573_7468726561645f6964 : (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) -> (Uint63.t) =
        fun a0 -> a0.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.tid

      (* native kernel_runtime_logging_primitives.print_dump *)
      let soma_native_6b65726e656c5f72756e74696d655f6c6f6767696e675f7072696d697469766573_7072696e745f64756d70 : ((Soma_callable_9ee31bf6db74ea3f9fadda3e7e74e5184f590c4b7c17f2d52aff51f53c051b15.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * (Uint63.t))))))))))) -> (unit) =
        fun (a0, (a1, (a2, (a3, (a4, (a5, (a6, (a7, (a8, (a9, a10)))))))))) -> Fun.id a0 "[%d/%d] fault: esr=%#x far=%#x pc=%#x sp=%#x lr=%#x x0=%#x x1=%#x x2=%#x" a1 a2 a3 a4 a5 a6 a7 a8 a9 a10

      (* native kernel_runtime_logging_primitives.explain *)
      let soma_native_6b65726e656c5f72756e74696d655f6c6f6767696e675f7072696d697469766573_6578706c61696e : (Soma_handles.exception_value) -> (string) =
        fun a0 -> Printexc.to_string a0

      (* native kernel_runtime_logging_primitives.print_block *)
      let soma_native_6b65726e656c5f72756e74696d655f6c6f6767696e675f7072696d697469766573_7072696e745f626c6f636b : ((Soma_callable_cf2467c4272ef4d24b6405ab8fcb4a845da3443426e6f3b8e1d1babdb1606d43.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * (Uint63.t))))))) -> (unit) =
        fun (a0, (a1, (a2, (a3, (a4, (a5, a6)))))) -> Fun.id a0 "[%d/%d] blocks in sys %d(%#x, %#x, %#x)" a1 a2 a3 a4 a5 a6

      (* native kernel_runtime_logging_primitives.print_error *)
      let soma_native_6b65726e656c5f72756e74696d655f6c6f6767696e675f7072696d697469766573_7072696e745f6572726f72 : ((Soma_callable_52216d5cfb6c600307e02a23e33b79007730fd7cef643e44e5c362ba722ce224.t) * ((Uint63.t) * ((Uint63.t) * (string)))) -> (unit) =
        fun (a0, (a1, (a2, a3))) -> Fun.id a0 "[%d] syscall %d raised %s" a1 a2 a3

      (* native kernel_program_root_primitives.changed_value *)
      let soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_6368616e6765645f76616c7565 : (unit) -> ((unit) Lwt_condition.t) =
        fun a0 -> changed

      (* native kernel_program_root_primitives.make_entry *)
      let soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_6d616b655f656e747279 : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> string list -> string -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node * string) option) -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node -> Uint63.t -> string Soma_handles.promise) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc option -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) -> (string -> string -> string) -> (Uint63.t -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> Kernel_objects.Layout.fd option) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj -> unit) -> (unit -> Guest.ctx) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> Guest.ctx -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) -> bool Soma_handles.reference -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> string list -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> string -> string list -> string list -> Uint63.t Soma_handles.promise) Soma_handles.reference -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> unit) -> (Uint63.t, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) Soma_effect.table -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> unit) Soma_handles.reference -> (unit -> unit) -> (unit -> unit Soma_handles.promise) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj -> string -> Uint63.t Soma_handles.promise) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (string, ((string * string) list, (string list, ((unit -> string Soma_handles.promise) option, ((string -> unit Soma_handles.promise), ((string -> unit Soma_handles.promise), Uint63.t option Soma_handles.promise) Soma_effect.callback) Soma_effect.callback) Soma_effect.callback) Soma_effect.callback) Soma_effect.callback) Soma_effect.callback -> (Uint63.t, (Uint63.t, string Soma_handles.promise) Soma_effect.callback) Soma_effect.callback -> (Uint63.t, (string, unit Soma_handles.promise) Soma_effect.callback) Soma_effect.callback -> (string * string) list -> Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> string -> Uint63.t -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Guest.ctx, unit -> string Soma_handles.promise, string -> unit Soma_handles.promise, Tty.t, Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io) Kernel_program.NativeBindings.effects) =
        fun a0 -> Kernel_program_provider.make

      (* native kernel_program_root_primitives.spawn_value *)
      let soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_737061776e5f76616c7565 : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> unit) Soma_handles.reference) =
        fun a0 -> spawn_thread_ref

      (* native kernel_program_root_primitives.trace_value *)
      let soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_74726163655f76616c7565 : (unit) -> (bool Soma_handles.reference) =
        fun a0 -> trace

      (* native kernel_program_root_primitives.builtin_logger_value *)
      let soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_6275696c74696e5f6c6f676765725f76616c7565 : (unit) -> ((Soma_callable_04736b36d0ccb876d48f184bf5ee7e9e5222334334b4726c5e6308583d2c39a8.t, unit) Soma_effect.callback -> unit) =
        fun a0 -> Log.info

      (* native kernel_program_root_primitives.program_log_entry *)
      let soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_70726f6772616d5f6c6f675f656e747279 : (unit) -> (((Soma_callable_04736b36d0ccb876d48f184bf5ee7e9e5222334334b4726c5e6308583d2c39a8.t, unit) Soma_effect.callback -> unit) -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> string list -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> unit) =
        fun a0 -> Kernel_runtime_logging.log_program

      (* native kernel_program_root_primitives.context_value *)
      let soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_636f6e746578745f76616c7565 : (unit) -> (unit -> Guest.ctx) =
        fun a0 -> Guest.ctx_new

      (* native kernel_program_root_primitives.io_value *)
      let soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_696f5f76616c7565 : (unit) -> (Soma_callable_9385b4413fbe0e53cb1b42ed254621310217444a9b27364b5d17928c4e713866.t) =
        fun a0 -> Shell.make_io

      (* native kernel_program_root_primitives.hooks_value *)
      let soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_686f6f6b735f76616c7565 : (unit) -> (Soma_callable_e35640abdb5d3c3731c11b9cb264af8a2a48e1cf79f5a0c1f1d3a2e149909595.t Soma_handles.reference) =
        fun a0 -> action_hook

      (* native kernel_program_root_primitives.return_value *)
      let soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_72657475726e5f76616c7565 : (unit) -> (string -> string Soma_handles.promise) =
        fun a0 -> Lwt.return

      (* native kernel_program_root_primitives.launch_entry *)
      let soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_6c61756e63685f656e747279 : (unit) -> ((string -> string Soma_handles.promise) -> string -> (string -> string list -> string list -> (unit -> string Soma_handles.promise) -> (Uint63.t * string * string) Soma_handles.promise) -> Soma_callable_846c076692c3a7d5b8affd3331397e38d23104277b3b0f2b47814b1113752e19.t) =
        fun a0 -> Kernel_program_provider.launch

      (* native kernel_program_root_primitives.run_entry *)
      let soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_72756e5f656e747279 : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Guest.ctx, unit -> string Soma_handles.promise, string -> unit Soma_handles.promise, Tty.t, Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io) Kernel_program.NativeBindings.effects -> string -> string list -> string list -> (unit -> string Soma_handles.promise) -> (Uint63.t * string * string) Soma_handles.promise) =
        fun a0 -> Program_runtime.run_program_native

      (* native kernel_program_root_primitives.head_value *)
      let soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_686561645f76616c7565 : (unit) -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node -> Uint63.t -> string Soma_handles.promise) =
        fun a0 -> Elf.head

      (* native kernel_program_root_primitives.builtin_entry *)
      let soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_6275696c74696e5f656e747279 : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Guest.ctx, unit -> string Soma_handles.promise, string -> unit Soma_handles.promise, Tty.t, Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io) Kernel_program.NativeBindings.effects -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Guest.ctx -> string -> string list -> string list -> unit) =
        fun a0 -> Program_runtime.run_builtin_native

      (* native kernel_program_root_primitives.find_value *)
      let soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_66696e645f76616c7565 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> string list -> string -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node * string) option) =
        fun a0 -> find_exec

      (* native kernel_program_root_primitives.construct_spawn *)
      let soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_636f6e7374727563745f737061776e : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> string -> (string * string) list -> string list -> (unit -> string Soma_handles.promise) option -> (string -> unit Soma_handles.promise) -> (string -> unit Soma_handles.promise) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Guest.ctx, unit -> string Soma_handles.promise, string -> unit Soma_handles.promise, Tty.t, Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io, Uint63.t option) Kernel_program.program_action) =
        fun a0 -> Program.spawn_program

      (* native kernel_program_root_primitives.install_value *)
      let soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_696e7374616c6c5f76616c7565 : (unit) -> (Soma_callable_f7a87a15cbed665a8f2deaa6f0e4ac7e40cb850bad373b40d4a1fb249d8c1a26.t) =
        fun a0 -> install_fd

      (* native kernel_program_root_primitives.label_public_spawn *)
      let soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_6c6162656c5f7075626c69635f737061776e : (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> string -> (string * string) list -> string list -> (unit -> string Soma_handles.promise) option -> (string -> unit Soma_handles.promise) -> (string -> unit Soma_handles.promise) -> Uint63.t option Soma_handles.promise) -> (Soma_callable_214d9756f15d81b3177b1936fbf15ac1e390537d6e39af6aff2474676d5c250c.t) =
        fun a0 -> (fun value0 ~cwd:value1 ~env:value2 value3 ~stdin:value4 ~out:value5 ~err:value6 -> a0 value0 value1 value2 value3 value4 value5 value6)

      (* native kernel_program_root_primitives.perform_entry *)
      let soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_706572666f726d5f656e747279 : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Guest.ctx, unit -> string Soma_handles.promise, string -> unit Soma_handles.promise, Tty.t, Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io) Kernel_program.NativeBindings.effects -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Guest.ctx, unit -> string Soma_handles.promise, string -> unit Soma_handles.promise, Tty.t, Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io, Uint63.t option) Kernel_program.program_action -> Uint63.t option Soma_handles.promise) =
        fun a0 -> Program_runtime.perform

      (* native kernel_program_root_primitives.thread_value *)
      let soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_7468726561645f76616c7565 : (unit) -> (Soma_callable_53f9c62e9ba4204c1abfcb2ad2e253638bfd4b533f9936b8167ccb0723f6a07b.t) =
        fun a0 -> new_thread

      (* native kernel_program_root_primitives.exec_value *)
      let soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_657865635f76616c7565 : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> string -> string list -> string list -> Uint63.t Soma_handles.promise) Soma_handles.reference) =
        fun a0 -> do_execve_ref

      (* native kernel_program_root_primitives.normalize_value *)
      let soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_6e6f726d616c697a655f76616c7565 : (unit) -> (Soma_callable_4f77bbe1bff36eaaf7c7b7ebaff2fc9602ff7330a1b5cab092fe002630ae1d16.t) =
        fun a0 -> Vfs.normalize

      (* native kernel_program_root_primitives.exit_value *)
      let soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_657869745f76616c7565 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> unit) =
        fun a0 -> proc_exit

      (* native kernel_program_root_primitives.providers_entry *)
      let soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_70726f7669646572735f656e747279 : (unit) -> (Soma_callable_bda84d4b2d2e6019dbbde078a48eb910e8121104b8d2dcbd1330e19eee5ecea6.t -> Soma_callable_4f77bbe1bff36eaaf7c7b7ebaff2fc9602ff7330a1b5cab092fe002630ae1d16.t -> Soma_callable_f5c2df665f9a7eeca093d95cf7d5c42dd82c80958408c767c515f27402e123f4.t -> Soma_callable_f7a87a15cbed665a8f2deaa6f0e4ac7e40cb850bad373b40d4a1fb249d8c1a26.t -> Soma_callable_53f9c62e9ba4204c1abfcb2ad2e253638bfd4b533f9936b8167ccb0723f6a07b.t -> (unit) Lwt_condition.t -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc option -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) * ((string -> string -> string) * ((Uint63.t -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj) * ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj -> unit) * ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> Guest.ctx -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) * (unit -> unit Soma_handles.promise))))))) =
        fun a0 -> Kernel_program_provider.label_providers

      (* native kernel_program_root_primitives.object_value *)
      let soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_6f626a6563745f76616c7565 : (unit) -> (Soma_callable_f5c2df665f9a7eeca093d95cf7d5c42dd82c80958408c767c515f27402e123f4.t) =
        fun a0 -> mkobj

      (* native kernel_program_root_primitives.borrow_context *)
      let soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_626f72726f775f636f6e74657874 : (unit) -> (Uint63.t -> Guest.ctx) =
        fun a0 -> Fun.id

      (* native kernel_program_root_primitives.get_fd_value *)
      let soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_6765745f66645f76616c7565 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> Kernel_objects.Layout.fd option) =
        fun a0 -> get_fd

      (* native kernel_program_root_primitives.registry_value *)
      let soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_72656769737472795f76616c7565 : (unit) -> ((Uint63.t, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) Soma_effect.table) =
        fun a0 -> procs

      (* native kernel_program_root_primitives.open_value *)
      let soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_6f70656e5f76616c7565 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj -> unit) =
        fun a0 -> obj_open

      (* native kernel_program_root_primitives.write_value *)
      let soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_77726974655f76616c7565 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj -> string -> Uint63.t Soma_handles.promise) =
        fun a0 -> obj_write

      (* native kernel_program_root_primitives.factory_entry *)
      let soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_666163746f72795f656e747279 : (unit) -> (Soma_callable_9385b4413fbe0e53cb1b42ed254621310217444a9b27364b5d17928c4e713866.t -> Soma_callable_e35640abdb5d3c3731c11b9cb264af8a2a48e1cf79f5a0c1f1d3a2e149909595.t Soma_handles.reference -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (string, ((string * string) list, (string list, ((unit -> string Soma_handles.promise) option, ((string -> unit Soma_handles.promise), ((string -> unit Soma_handles.promise), Uint63.t option Soma_handles.promise) Soma_effect.callback) Soma_effect.callback) Soma_effect.callback) Soma_effect.callback) Soma_effect.callback) Soma_effect.callback -> (Uint63.t, (Uint63.t, string Soma_handles.promise) Soma_effect.callback) Soma_effect.callback -> (Uint63.t, (string, unit Soma_handles.promise) Soma_effect.callback) Soma_effect.callback -> (string * string) list -> Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io) =
        fun a0 -> Kernel_program_provider.shell_factory

      (* native kernel_program_root_primitives.builtin_log_entry *)
      let soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_6275696c74696e5f6c6f675f656e747279 : (unit) -> (((Soma_callable_04736b36d0ccb876d48f184bf5ee7e9e5222334334b4726c5e6308583d2c39a8.t, unit) Soma_effect.callback -> unit) -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> string -> Uint63.t -> unit) =
        fun a0 -> Kernel_runtime_logging.log_builtin

      (* native kernel_program_root_primitives.notify_value *)
      let soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_6e6f746966795f76616c7565 : (unit) -> (unit -> unit) =
        fun a0 -> notify

      (* native kernel_program_root_primitives.process_value *)
      let soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_70726f636573735f76616c7565 : (unit) -> (Soma_callable_bda84d4b2d2e6019dbbde078a48eb910e8121104b8d2dcbd1330e19eee5ecea6.t) =
        fun a0 -> new_proc

      (* native kernel_program_root_primitives.program_logger_value *)
      let soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_70726f6772616d5f6c6f676765725f76616c7565 : (unit) -> ((Soma_callable_04736b36d0ccb876d48f184bf5ee7e9e5222334334b4726c5e6308583d2c39a8.t, unit) Soma_effect.callback -> unit) =
        fun a0 -> Log.info

      (* native kernel_program_provider_primitives.format_error *)
      let soma_native_6b65726e656c5f70726f6772616d5f70726f76696465725f7072696d697469766573_666f726d61745f6572726f72 : (unit) -> (string -> Uint63.t -> string) =
        fun a0 -> Printf.sprintf "sh: %s: cannot execute (errno %d)\n"

      (* native kernel_program_provider_primitives.process_state_of *)
      let soma_native_6b65726e656c5f70726f6772616d5f70726f76696465725f7072696d697469766573_70726f636573735f73746174655f6f66 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> (fun (record : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) -> record.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.process_state)

      (* native kernel_program_provider_primitives.build *)
      let soma_native_6b65726e656c5f70726f6772616d5f70726f76696465725f7072696d697469766573_6275696c64 : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> string -> string list -> string -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node * string) option) -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node -> Uint63.t option) -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node -> Uint63.t -> string Soma_handles.promise) -> ((unit -> string Soma_handles.promise) -> string Soma_handles.promise) -> ((string, unit Soma_handles.promise) Soma_effect.callback -> string -> unit Soma_handles.promise) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc option -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Kernel_program.program_reset -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> string -> unit) -> (string -> string -> string) -> (string -> Uint63.t) -> (Uint63.t -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe) -> (Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe -> string -> unit) -> (Uint63.t -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe) Kernel_program.program_object -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj option) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj -> unit) -> (unit -> Guest.ctx) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> Guest.ctx -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) -> (unit -> bool) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> string list -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> string -> string list -> string list -> Uint63.t Soma_handles.promise) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> unit) -> (Uint63.t -> unit) -> (string -> Uint63.t -> string) -> ((string -> unit Soma_handles.promise) -> string -> unit Soma_handles.promise) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread list) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe -> string) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe -> Uint63.t) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe -> unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe -> Uint63.t) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe -> Uint63.t -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t option) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> unit) -> (unit -> unit) -> (unit -> unit Soma_handles.promise) -> (string -> Uint63.t option) -> (string -> Uint63.t -> Uint63.t -> string) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Tty.t) Kernel_program.program_read_view) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe -> Uint63.t -> Uint63.t -> string) -> (Tty.t -> bool) -> (Tty.t -> Uint63.t -> string) -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node -> string Soma_handles.promise) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj -> Uint63.t) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj -> Uint63.t -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj -> string -> Uint63.t Soma_handles.promise) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Guest.ctx -> Kernel_program.program_thread_spec -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (string, ((string * string) list, (string list, ((unit -> string Soma_handles.promise) option, ((string -> unit Soma_handles.promise), ((string -> unit Soma_handles.promise), Uint63.t option Soma_handles.promise) Soma_effect.callback) Soma_effect.callback) Soma_effect.callback) Soma_effect.callback) Soma_effect.callback) Soma_effect.callback -> (Uint63.t, (Uint63.t, string Soma_handles.promise) Soma_effect.callback) Soma_effect.callback -> (Uint63.t, (string, unit Soma_handles.promise) Soma_effect.callback) Soma_effect.callback -> (string * string) list -> Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io) -> (Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io -> string list -> Uint63.t Soma_handles.promise) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> string -> Uint63.t -> unit) -> ((unit, unit Soma_handles.promise) Soma_effect.callback -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Guest.ctx, unit -> string Soma_handles.promise, string -> unit Soma_handles.promise, Tty.t, Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io) Kernel_program.NativeBindings.effects) =
        fun a0 -> Kernel_program.NativeBindings.build_effects

      (* native kernel_program_provider_primitives.index *)
      let soma_native_6b65726e656c5f70726f6772616d5f70726f76696465725f7072696d697469766573_696e646578 : (unit) -> (string -> char -> Uint63.t option) =
        fun a0 -> String.index_opt

      (* native kernel_program_provider_primitives.reset *)
      let soma_native_6b65726e656c5f70726f6772616d5f70726f76696465725f7072696d697469766573_7265736574 : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> unit) -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Kernel_program.program_reset -> unit) =
        fun a0 -> Kernel_program.NativeBindings.reset_with

      (* native kernel_program_provider_primitives.slice *)
      let soma_native_6b65726e656c5f70726f6772616d5f70726f76696465725f7072696d697469766573_736c696365 : (unit) -> (string -> Uint63.t -> Uint63.t -> string) =
        fun a0 -> String.sub

      (* native kernel_program_provider_primitives.idle_pipe *)
      let soma_native_6b65726e656c5f70726f6772616d5f70726f76696465725f7072696d697469766573_69646c655f70697065 : (unit) -> (Uint63.t -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe) =
        fun a0 -> Kernel_network_storage.idle_pipe

      (* native kernel_program_provider_primitives.make_object *)
      let soma_native_6b65726e656c5f70726f6772616d5f70726f76696465725f7072696d697469766573_6d616b655f6f626a656374 : (unit) -> ((Uint63.t -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj) -> Uint63.t -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe) Kernel_program.program_object -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj) =
        fun a0 -> Kernel_program_storage.new_object

      (* native kernel_program_provider_primitives.program_fields *)
      let soma_native_6b65726e656c5f70726f6772616d5f70726f76696465725f7072696d697469766573_70726f6772616d5f6669656c6473 : (unit) -> (Kernel_process_access.operations -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t) * ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> unit) * ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> string -> unit) * ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> unit) * ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> unit) * ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> unit) * ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> unit) * ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread list) * ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t option) * (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> unit))))))))))) =
        fun a0 -> Kernel_process_access.program_fields

      (* native kernel_program_provider_primitives.current_directory *)
      let soma_native_6b65726e656c5f70726f6772616d5f70726f76696465725f7072696d697469766573_63757272656e745f6469726563746f7279 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> string) =
        fun a0 -> Kernel_process.read_cwd

      (* native kernel_program_provider_primitives.pipe_factory *)
      let soma_native_6b65726e656c5f70726f6772616d5f70726f76696465725f7072696d697469766573_706970655f666163746f7279 : (unit) -> (Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe) =
        fun a0 -> Kernel_network_storage.make_pipe_storage

      (* native kernel_program_provider_primitives.label_spawn *)
      let soma_native_6b65726e656c5f70726f6772616d5f70726f76696465725f7072696d697469766573_6c6162656c5f737061776e : (string -> (string * string) list -> string list -> (unit -> string Soma_handles.promise) option -> (string -> unit Soma_handles.promise) -> (string -> unit Soma_handles.promise) -> Uint63.t option Soma_handles.promise) -> (Soma_callable_9d7f0cdb1310f9a6653d207012044d9cb46f23ac776d90f621297c15998cfc80.t) =
        fun a0 -> (fun ~cwd:value0 ~env:value1 value2 ~stdin:value3 ~out:value4 ~err:value5 -> a0 value0 value1 value2 value3 value4 value5)

      (* native kernel_program_provider_primitives.shell_run *)
      let soma_native_6b65726e656c5f70726f6772616d5f70726f76696465725f7072696d697469766573_7368656c6c5f72756e : (unit) -> (Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> Shell.run

      (* native kernel_program_provider_primitives.fields *)
      let soma_native_6b65726e656c5f70726f6772616d5f70726f76696465725f7072696d697469766573_6669656c6473 : (unit) -> (Kernel_process_access.operations) =
        fun a0 -> Kernel_process_access.fields

      (* native kernel_program_provider_primitives.remove_process *)
      let soma_native_6b65726e656c5f70726f6772616d5f70726f76696465725f7072696d697469766573_72656d6f76655f70726f63657373 : (unit) -> ((Uint63.t, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) Soma_effect.table -> Uint63.t -> unit) =
        fun a0 -> Hashtbl.remove

      (* native kernel_program_provider_primitives.stores *)
      let soma_native_6b65726e656c5f70726f6772616d5f70726f76696465725f7072696d697469766573_73746f726573 : (unit) -> ((((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> Kernel_objects.Layout.fd option) -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj option) * ((Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj -> Uint63.t) * ((Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj -> Uint63.t -> unit) * ((Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe -> Uint63.t) * ((Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe -> Uint63.t -> unit) * ((Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe -> string -> unit) * ((Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe -> string) * ((Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe -> Uint63.t) * ((Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe -> unit) * ((Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe -> Uint63.t -> Uint63.t -> string) * (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Guest.ctx -> Kernel_program.program_thread_spec -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread)))))))))))) =
        fun a0 -> Kernel_program_storage.accessors

      (* native kernel_program_provider_primitives.copied_directory *)
      let soma_native_6b65726e656c5f70726f6772616d5f70726f76696465725f7072696d697469766573_636f706965645f6469726563746f7279 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> string -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> Kernel_process.with_cwd

      (* native kernel_program_provider_primitives.schedule *)
      let soma_native_6b65726e656c5f70726f6772616d5f70726f76696465725f7072696d697469766573_7363686564756c65 : (unit) -> ((unit, unit Soma_handles.promise) Soma_effect.callback -> unit) =
        fun a0 -> Lwt.async

      (* native kernel_program_provider_primitives.string_length *)
      let soma_native_6b65726e656c5f70726f6772616d5f70726f76696465725f7072696d697469766573_737472696e675f6c656e677468 : (unit) -> (string -> Uint63.t) =
        fun a0 -> String.length

      (* native kernel_program_provider_primitives.create_shell *)
      let soma_native_6b65726e656c5f70726f6772616d5f70726f76696465725f7072696d697469766573_6372656174655f7368656c6c : ((Soma_callable_9385b4413fbe0e53cb1b42ed254621310217444a9b27364b5d17928c4e713866.t) * ((Soma_callable_9d7f0cdb1310f9a6653d207012044d9cb46f23ac776d90f621297c15998cfc80.t option) * ((Uint63.t -> Uint63.t -> string Soma_handles.promise) * ((Uint63.t -> string -> unit Soma_handles.promise) * ((string) * (((string * string) list) * ((Soma_callable_e35640abdb5d3c3731c11b9cb264af8a2a48e1cf79f5a0c1f1d3a2e149909595.t) * (unit)))))))) -> (Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io) =
        fun (a0, (a1, (a2, (a3, (a4, (a5, (a6, a7))))))) -> a0 ?spawn:a1 ~read:a2 ~write:a3 ~cwd:a4 ~env:a5 ~action:a6 a7

      (* native kernel_program_provider_primitives.label_run *)
      let soma_native_6b65726e656c5f70726f6772616d5f70726f76696465725f7072696d697469766573_6c6162656c5f72756e : (string -> string list -> string list -> (Uint63.t * string * string) Soma_handles.promise) -> (Soma_callable_846c076692c3a7d5b8affd3331397e38d23104277b3b0f2b47814b1113752e19.t) =
        fun a0 -> (fun ~cwd:value0 ~env:value1 value2 -> a0 value0 value1 value2)

      (* native kernel_program_provider_primitives.read_ref *)
      let soma_native_6b65726e656c5f70726f6772616d5f70726f76696465725f7072696d697469766573_726561645f726566 : 'a. (unit) -> ('a Soma_handles.reference -> 'a) =
        fun a0 -> Stdlib.( ! )

      (* native kernel_program_provider_primitives.copy_owner *)
      let soma_native_6b65726e656c5f70726f6772616d5f70726f76696465725f7072696d697469766573_636f70795f6f776e6572 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) =
        fun a0 -> (fun p0 -> ({ Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.process_state = p0 } : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc))

      (* native kernel_program_provider_primitives.borrow_sink *)
      let soma_native_6b65726e656c5f70726f6772616d5f70726f76696465725f7072696d697469766573_626f72726f775f73696e6b : (unit) -> ((string, unit Soma_handles.promise) Soma_effect.callback -> string -> unit Soma_handles.promise) =
        fun a0 -> Fun.id

      (* native kernel_program_provider_primitives.read_view *)
      let soma_native_6b65726e656c5f70726f6772616d5f70726f76696465725f7072696d697469766573_726561645f76696577 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Tty.t) Kernel_program.program_read_view) =
        fun a0 -> Kernel_program_storage.read_object

      (* native kernel_program_provider_primitives.file_mode *)
      let soma_native_6b65726e656c5f70726f6772616d5f70726f76696465725f7072696d697469766573_66696c655f6d6f6465 : (unit) -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node -> Uint63.t option) =
        fun a0 -> Kernel_program_storage.file_mode

      (* native kernel_program_provider_primitives.file_read *)
      let soma_native_6b65726e656c5f70726f6772616d5f70726f76696465725f7072696d697469766573_66696c655f72656164 : (unit) -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node -> string Soma_handles.promise) =
        fun a0 -> Vfs.read_string

      (* native kernel_program_provider_primitives.borrow_spawn *)
      let soma_native_6b65726e656c5f70726f6772616d5f70726f76696465725f7072696d697469766573_626f72726f775f737061776e : (unit) -> ((string, ((string * string) list, (string list, ((unit -> string Soma_handles.promise) option, ((string -> unit Soma_handles.promise), ((string -> unit Soma_handles.promise), Uint63.t option Soma_handles.promise) Soma_effect.callback) Soma_effect.callback) Soma_effect.callback) Soma_effect.callback) Soma_effect.callback) Soma_effect.callback -> string -> (string * string) list -> string list -> (unit -> string Soma_handles.promise) option -> (string -> unit Soma_handles.promise) -> (string -> unit Soma_handles.promise) -> Uint63.t option Soma_handles.promise) =
        fun a0 -> Fun.id

      (* native kernel_program_provider_primitives.tty_ready *)
      let soma_native_6b65726e656c5f70726f6772616d5f70726f76696465725f7072696d697469766573_7474795f7265616479 : (unit) -> (Tty.t -> bool) =
        fun a0 -> Tty.readable

      (* native kernel_program_provider_primitives.tty_read *)
      let soma_native_6b65726e656c5f70726f6772616d5f70726f76696465725f7072696d697469766573_7474795f72656164 : (unit) -> (Tty.t -> Uint63.t -> string) =
        fun a0 -> Tty.read

      (* native kernel_program_labels.new_process *)
      let soma_native_6b65726e656c5f70726f6772616d5f6c6162656c73_6e65775f70726f63657373 : ((Soma_callable_bda84d4b2d2e6019dbbde078a48eb910e8121104b8d2dcbd1330e19eee5ecea6.t) * ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc option) * (unit))) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) =
        fun (a0, (a1, a2)) -> a0 ?parent:a1 a2

      (* native kernel_program_labels.new_object *)
      let soma_native_6b65726e656c5f70726f6772616d5f6c6162656c73_6e65775f6f626a656374 : ((Soma_callable_f5c2df665f9a7eeca093d95cf7d5c42dd82c80958408c767c515f27402e123f4.t) * ((Uint63.t option) * ((string option) * (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind)))) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj) =
        fun (a0, (a1, (a2, a3))) -> a0 ?fl:a1 ?path:a2 a3

      (* native kernel_program_labels.new_thread *)
      let soma_native_6b65726e656c5f70726f6772616d5f6c6162656c73_6e65775f746872656164 : ((Soma_callable_53f9c62e9ba4204c1abfcb2ad2e253638bfd4b533f9936b8167ccb0723f6a07b.t) * ((Uint63.t option) * ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) * (Guest.ctx)))) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) =
        fun (a0, (a1, (a2, a3))) -> a0 ?tid:a1 a2 a3

      (* native kernel_program_labels.await *)
      let soma_native_6b65726e656c5f70726f6772616d5f6c6162656c73_6177616974 : (unit) -> (Soma_callable_11a0a80248654eb715c2792cd828dead1dade3dc536f87609b9205b524deeb98.t) =
        fun a0 -> Lwt_condition.wait

      (* native kernel_program_labels.await_no_mutex *)
      let soma_native_6b65726e656c5f70726f6772616d5f6c6162656c73_61776169745f6e6f5f6d75746578 : ((Soma_callable_11a0a80248654eb715c2792cd828dead1dade3dc536f87609b9205b524deeb98.t) * ((Lwt_mutex.t option) * ((unit) Lwt_condition.t))) -> (unit Soma_handles.promise) =
        fun (a0, (a1, a2)) -> a0 ?mutex:a1 a2

      (* native kernel_program_labels.normalize *)
      let soma_native_6b65726e656c5f70726f6772616d5f6c6162656c73_6e6f726d616c697a65 : ((Soma_callable_4f77bbe1bff36eaaf7c7b7ebaff2fc9602ff7330a1b5cab092fe002630ae1d16.t) * ((string) * (string))) -> (string) =
        fun (a0, (a1, a2)) -> a0 ~cwd:a1 a2

      (* native kernel_program_labels.put_descriptor *)
      let soma_native_6b65726e656c5f70726f6772616d5f6c6162656c73_7075745f64657363726970746f72 : ((Soma_callable_f7a87a15cbed665a8f2deaa6f0e4ac7e40cb850bad373b40d4a1fb249d8c1a26.t) * ((bool option) * ((Uint63.t option) * ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) * (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj))))) -> (Uint63.t) =
        fun (a0, (a1, (a2, (a3, a4)))) -> a0 ?cloexec:a1 ?min:a2 a3 a4

      (* native kernel_proc_layout_native.read_process_state *)
      let soma_native_6b65726e656c5f70726f635f6c61796f75745f6e6174697665_726561645f70726f636573735f7374617465 : (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> a0.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.process_state

      (* native kernel_proc_layout_native.read_owned_span *)
      let soma_native_6b65726e656c5f70726f635f6c61796f75745f6e6174697665_726561645f6f776e65645f7370616e : (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) -> (((Uint63.t * Uint63.t) * Uint63.t) option) =
        fun a0 -> a0.Kernel_process.proc_owned_space

      (* native kernel_objects_native.null_object *)
      let soma_native_6b65726e656c5f6f626a656374735f6e6174697665_6e756c6c5f6f626a656374 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind) =
        fun a0 -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Null

      (* native kernel_deferred_logging_primitives.print_denied *)
      let soma_native_6b65726e656c5f64656665727265645f6c6f6767696e675f7072696d697469766573_7072696e745f64656e696564 : ((Soma_callable_04736b36d0ccb876d48f184bf5ee7e9e5222334334b4726c5e6308583d2c39a8.t) * ((Uint63.t) * ((string) * (Uint63.t)))) -> (unit) =
        fun (a0, (a1, (a2, a3))) -> Fun.id a0 "[%d] connect to %s:%d denied by egress policy" a1 a2 a3

      (* native kernel_deferred_logging_primitives.join_arguments *)
      let soma_native_6b65726e656c5f64656665727265645f6c6f6767696e675f7072696d697469766573_6a6f696e5f617267756d656e7473 : (string list) -> (string) =
        fun a0 -> String.concat " " a0

      (* native kernel_deferred_logging_primitives.print_dns *)
      let soma_native_6b65726e656c5f64656665727265645f6c6f6767696e675f7072696d697469766573_7072696e745f646e73 : ((Soma_callable_65d439d1fdd7872f17017e1a2c79e09002d957d6db02057696762e05a9154bb2.t) * (string)) -> (unit) =
        fun (a0, a1) -> Fun.id a0 "udp send: dns query %s" a1

      (* native kernel_deferred_logging_primitives.print_program *)
      let soma_native_6b65726e656c5f64656665727265645f6c6f6767696e675f7072696d697469766573_7072696e745f70726f6772616d : ((Soma_callable_04736b36d0ccb876d48f184bf5ee7e9e5222334334b4726c5e6308583d2c39a8.t) * ((Uint63.t) * ((string) * (Uint63.t)))) -> (unit) =
        fun (a0, (a1, (a2, a3))) -> Fun.id a0 "[%d] shell runs %s as [%d]" a1 a2 a3

      (* native kernel_deferred_logging_primitives.buffer_text *)
      let soma_native_6b65726e656c5f64656665727265645f6c6f6767696e675f7072696d697469766573_6275666665725f74657874 : (Soma_effect.text_buffer) -> (string) =
        fun a0 -> Buffer.contents a0

      (* native kernel_deferred_logging_primitives.print_exec *)
      let soma_native_6b65726e656c5f64656665727265645f6c6f6767696e675f7072696d697469766573_7072696e745f65786563 : ((Soma_callable_b5a84e1d79fc47cef6d9adbb40664ab3b387eed8e1eb1d0da075e89d846b33bc.t) * ((string) * (string))) -> (unit) =
        fun (a0, (a1, a2)) -> Fun.id a0 "execve %s: %s" a1 a2

      (* native kernel_deferred_logging_primitives.print_path *)
      let soma_native_6b65726e656c5f64656665727265645f6c6f6767696e675f7072696d697469766573_7072696e745f70617468 : ((Soma_callable_b312915894b56aaa8ba4bc1728e1c55324f2e57bf67ca02f5fedd7e71ae5f65f.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * (string))))) -> (unit) =
        fun (a0, (a1, (a2, (a3, a4)))) -> Fun.id a0 "[%d/%d] sys %d path %S" a1 a2 a3 a4

      (* native kernel_deferred_logging_primitives.print_connect_error *)
      let soma_native_6b65726e656c5f64656665727265645f6c6f6767696e675f7072696d697469766573_7072696e745f636f6e6e6563745f6572726f72 : ((Soma_callable_50306874669c378f807358942744d73e5092ececeb91241b74157f8a67a4e5f2.t) * ((Uint63.t) * ((string) * ((Uint63.t) * (string))))) -> (unit) =
        fun (a0, (a1, (a2, (a3, a4)))) -> Fun.id a0 "[%d] connect %s:%d failed: %s" a1 a2 a3 a4

      (* native kernel_deferred_logging_primitives.print_unknown *)
      let soma_native_6b65726e656c5f64656665727265645f6c6f6767696e675f7072696d697469766573_7072696e745f756e6b6e6f776e : ((Soma_callable_715631601db1a17a3ceb3bed7170ec8cd27d7978e6023baf1dd0d5e79e319761.t) * ((Uint63.t) * (Uint63.t))) -> (unit) =
        fun (a0, (a1, a2)) -> Fun.id a0 "[%d] unimplemented syscall %d" a1 a2

      (* native kernel_deferred_logging_primitives.print_builtin *)
      let soma_native_6b65726e656c5f64656665727265645f6c6f6767696e675f7072696d697469766573_7072696e745f6275696c74696e : ((Soma_callable_04736b36d0ccb876d48f184bf5ee7e9e5222334334b4726c5e6308583d2c39a8.t) * ((Uint63.t) * ((string) * (Uint63.t)))) -> (unit) =
        fun (a0, (a1, (a2, a3))) -> Fun.id a0 "[%d] builtin %s exited %d" a1 a2 a3

      (* native kernel_deferred_logging_primitives.print_connect *)
      let soma_native_6b65726e656c5f64656665727265645f6c6f6767696e675f7072696d697469766573_7072696e745f636f6e6e656374 : ((Soma_callable_04736b36d0ccb876d48f184bf5ee7e9e5222334334b4726c5e6308583d2c39a8.t) * ((Uint63.t) * ((string) * (Uint63.t)))) -> (unit) =
        fun (a0, (a1, (a2, a3))) -> Fun.id a0 "[%d] connect %s:%d" a1 a2 a3

      (* native kernel_program_storage_primitives.null_kind *)
      let soma_native_6b65726e656c5f70726f6772616d5f73746f726167655f7072696d697469766573_6e756c6c5f6b696e64 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind) =
        fun a0 -> Kernel_objects.null_kind

      (* native kernel_program_storage_primitives.pipe_buffer *)
      let soma_native_6b65726e656c5f70726f6772616d5f73746f726167655f7072696d697469766573_706970655f627566666572 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe -> Soma_effect.text_buffer) =
        fun a0 -> (fun (record : Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe) -> record.Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pbuf)

      (* native kernel_program_storage_primitives.pipe_reader *)
      let soma_native_6b65726e656c5f70726f6772616d5f73746f726167655f7072696d697469766573_706970655f726561646572 : (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind) =
        fun a0 -> Kernel_objects.Layout.PipeR a0

      (* native kernel_program_storage_primitives.pipe_writer *)
      let soma_native_6b65726e656c5f70726f6772616d5f73746f726167655f7072696d697469766573_706970655f777269746572 : (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind) =
        fun a0 -> Kernel_objects.Layout.PipeW a0

      (* native kernel_program_storage_primitives.position *)
      let soma_native_6b65726e656c5f70726f6772616d5f73746f726167655f7072696d697469766573_706f736974696f6e : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj -> Uint63.t) =
        fun a0 -> (fun (record : Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj) -> record.Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pos)

      (* native kernel_program_storage_primitives.view_other *)
      let soma_native_6b65726e656c5f70726f6772616d5f73746f726167655f7072696d697469766573_766965775f6f74686572 : (unit) -> (unit -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Tty.t) Kernel_program.program_read_view) =
        fun a0 -> Kernel_program.view_read_other

      (* native kernel_program_storage_primitives.writers *)
      let soma_native_6b65726e656c5f70726f6772616d5f73746f726167655f7072696d697469766573_77726974657273 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe -> Uint63.t) =
        fun a0 -> (fun (record : Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe) -> record.Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.writers)

      (* native kernel_program_storage_primitives.choose_object *)
      let soma_native_6b65726e656c5f70726f6772616d5f73746f726167655f7072696d697469766573_63686f6f73655f6f626a656374 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe) Kernel_program.program_object -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind) =
        fun a0 -> Kernel_program.select_object

      (* native kernel_program_storage_primitives.contents *)
      let soma_native_6b65726e656c5f70726f6772616d5f73746f726167655f7072696d697469766573_636f6e74656e7473 : (unit) -> (Soma_effect.text_buffer -> string) =
        fun a0 -> Buffer.contents

      (* native kernel_program_storage_primitives.view_pipe *)
      let soma_native_6b65726e656c5f70726f6772616d5f73746f726167655f7072696d697469766573_766965775f70697065 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Tty.t) Kernel_program.program_read_view) =
        fun a0 -> Kernel_program.view_read_pipe

      (* native kernel_program_storage_primitives.kind_of_node *)
      let soma_native_6b65726e656c5f70726f6772616d5f73746f726167655f7072696d697469766573_6b696e645f6f665f6e6f6465 : (unit) -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node -> Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.kind) =
        fun a0 -> (fun (record : Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node) -> record.Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.kind)

      (* native kernel_program_storage_primitives.view_regular *)
      let soma_native_6b65726e656c5f70726f6772616d5f73746f726167655f7072696d697469766573_766965775f726567756c6172 : (unit) -> (Vfs.node -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Tty.t) Kernel_program.program_read_view) =
        fun a0 -> Kernel_program.view_read_regular

      (* native kernel_program_storage_primitives.as_descriptor *)
      let soma_native_6b65726e656c5f70726f6772616d5f73746f726167655f7072696d697469766573_61735f64657363726970746f72 : (unit) -> (Kernel_objects.Layout.fd -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.fd) =
        fun a0 -> Fun.id

      (* native kernel_program_storage_primitives.node_mode *)
      let soma_native_6b65726e656c5f70726f6772616d5f73746f726167655f7072696d697469766573_6e6f64655f6d6f6465 : (unit) -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node -> Uint63.t) =
        fun a0 -> (fun (record : Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node) -> record.Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.mode)

      (* native kernel_program_storage_primitives.put_position *)
      let soma_native_6b65726e656c5f70726f6772616d5f73746f726167655f7072696d697469766573_7075745f706f736974696f6e : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj -> Uint63.t -> unit) =
        fun a0 -> (fun (record : Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj) value -> record.Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pos <- value)

      (* native kernel_program_storage_primitives.size *)
      let soma_native_6b65726e656c5f70726f6772616d5f73746f726167655f7072696d697469766573_73697a65 : (unit) -> (Soma_effect.text_buffer -> Uint63.t) =
        fun a0 -> Buffer.length

      (* native kernel_program_storage_primitives.clear *)
      let soma_native_6b65726e656c5f70726f6772616d5f73746f726167655f7072696d697469766573_636c656172 : (unit) -> (Soma_effect.text_buffer -> unit) =
        fun a0 -> Buffer.clear

      (* native kernel_program_storage_primitives.slice *)
      let soma_native_6b65726e656c5f70726f6772616d5f73746f726167655f7072696d697469766573_736c696365 : (unit) -> (Soma_effect.text_buffer -> Uint63.t -> Uint63.t -> string) =
        fun a0 -> Buffer.sub

      (* native kernel_program_storage_primitives.fd_object *)
      let soma_native_6b65726e656c5f70726f6772616d5f73746f726167655f7072696d697469766573_66645f6f626a656374 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.fd -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj) =
        fun a0 -> (fun (record : Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.fd) -> record.Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj)

      (* native kernel_program_storage_primitives.make_thread *)
      let soma_native_6b65726e656c5f70726f6772616d5f73746f726167655f7072696d697469766573_6d616b655f746872656164 : (unit) -> ((Uint63.t -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Guest.ctx -> Uint63.t -> bool -> Uint63.t -> (Uint63.t * Uint63.t * Uint63.t) -> Uint63.t list -> (unit -> unit) option -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Guest.ctx -> Kernel_program.program_thread_spec -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) =
        fun a0 -> Kernel_program.build_thread

      (* native kernel_program_storage_primitives.view_tty *)
      let soma_native_6b65726e656c5f70726f6772616d5f73746f726167655f7072696d697469766573_766965775f747479 : (unit) -> (Tty.t -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Tty.t) Kernel_program.program_read_view) =
        fun a0 -> Kernel_program.view_read_tty

      (* native kernel_program_storage_primitives.select_file *)
      let soma_native_6b65726e656c5f70726f6772616d5f73746f726167655f7072696d697469766573_73656c6563745f66696c65 : (unit) -> ((Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node -> unit -> Uint63.t option) -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node -> unit -> Uint63.t option) -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node -> unit -> Uint63.t option) -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node -> unit -> Uint63.t option) -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node -> unit -> Uint63.t option) -> Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node -> Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.kind -> Uint63.t option) =
        fun a0 -> (fun handler0 handler1 handler2 handler3 handler4 context value -> match value with | Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.File _ -> handler0 context () | Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.Dir _ -> handler1 context () | Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.Symlink _ -> handler2 context () | Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.Chr _ -> handler3 context () | Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.Builtin _ -> handler4 context ())

      (* native kernel_program_storage_primitives.select_read *)
      let soma_native_6b65726e656c5f70726f6772616d5f73746f726167655f7072696d697469766573_73656c6563745f72656164 : (unit) -> ((Vfs.node -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Tty.t) Kernel_program.program_read_view) -> (unit -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Tty.t) Kernel_program.program_read_view) -> (Tty.t -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Tty.t) Kernel_program.program_read_view) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Tty.t) Kernel_program.program_read_view) -> (unit -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Tty.t) Kernel_program.program_read_view) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Tty.t) Kernel_program.program_read_view) -> (unit -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Tty.t) Kernel_program.program_read_view) -> (unit -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Tty.t) Kernel_program.program_read_view) -> (unit -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Tty.t) Kernel_program.program_read_view) -> (unit -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Tty.t) Kernel_program.program_read_view) -> (unit -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Tty.t) Kernel_program.program_read_view) -> (unit -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Tty.t) Kernel_program.program_read_view) -> (unit -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Tty.t) Kernel_program.program_read_view) -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Tty.t) Kernel_program.program_read_view) =
        fun a0 -> (fun handler0 handler1 handler2 handler3 handler4 handler5 handler6 handler7 handler8 handler9 handler10 handler11 handler12 value -> match value with | Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Reg payload0 -> handler0 payload0 | Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Dirh _ -> handler1 () | Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Tty payload0 -> handler2 payload0 | Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.PipeR payload0 -> handler3 payload0 | Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.PipeW _ -> handler4 () | Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Sockpair { rx = payload0; _ } -> handler5 payload0 | Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Event _ -> handler6 () | Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Epoll _ -> handler7 () | Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Timer _ -> handler8 () | Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Null -> handler9 () | Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Zero -> handler10 () | Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Rand -> handler11 () | Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Sock _ -> handler12 ())

      (* native kernel_program_storage_primitives.kind_of_object *)
      let soma_native_6b65726e656c5f70726f6772616d5f73746f726167655f7072696d697469766573_6b696e645f6f665f6f626a656374 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind) =
        fun a0 -> (fun (record : Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj) -> record.Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.k)

      (* native kernel_program_storage_primitives.append *)
      let soma_native_6b65726e656c5f70726f6772616d5f73746f726167655f7072696d697469766573_617070656e64 : (unit) -> (Soma_effect.text_buffer -> string -> unit) =
        fun a0 -> Buffer.add_string

      (* native kernel_program_storage_primitives.borrow *)
      let soma_native_6b65726e656c5f70726f6772616d5f73746f726167655f7072696d697469766573_626f72726f77 : (unit) -> ((Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind) Soma_effect.callback -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind) =
        fun a0 -> Fun.id

      (* native kernel_program_storage_primitives.readers *)
      let soma_native_6b65726e656c5f70726f6772616d5f73746f726167655f7072696d697469766573_72656164657273 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe -> Uint63.t -> unit) =
        fun a0 -> (fun (record : Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe) value -> record.Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.readers <- value)

      (* native kernel_program_storage_primitives.thread_record *)
      let soma_native_6b65726e656c5f70726f6772616d5f73746f726167655f7072696d697469766573_7468726561645f7265636f7264 : (unit) -> (Uint63.t -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Guest.ctx -> Uint63.t -> bool -> Uint63.t -> (Uint63.t * Uint63.t * Uint63.t) -> Uint63.t list -> (unit -> unit) option -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) =
        fun a0 -> (fun p0 p1 p2 p3 p4 p5 p6 p7 p8 -> ({ Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.tid = p0; Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc = p1; Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.ctx = p2; Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.clear_tid = p3; Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.alive = p4; Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.sigmask = p5; Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.altstack = p6; Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.pending = p7; Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.interrupt = p8 } : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread))

    end
    (* Generated from soma/kernel_program_root.soma and its checked .exp; do not edit. *)

    type __ = Obj.t


    let __soma_brand_unit0 = object end


    let __soma_brand_bool = object end


    let __soma_brand_nat = object end


    let __soma_brand_option = object end


    let __soma_brand_prod = object end


    let __soma_brand_list = object end


    let __soma_brand_promise = object end


    let __soma_brand_deferred = object end


    let __soma_brand_reference = object end


    let __soma_brand_exception_value = object end


    let __soma_brand_ascii = object end


    let __soma_brand_string = object end


    let __soma_brand_callback = object end


    let __soma_brand_vector = object end


    let __soma_brand_text_buffer = object end


    let __soma_brand_table = object end


    let __soma_brand_triple = object end


    let __soma_brand_progress = object end


    let __soma_brand_program = object end
    let __soma_brand_entry = object end

    type guest_context = Guest.ctx

    type descriptor = Kernel_objects.Layout.fd

    type proc =
      Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc

    type thread =
      Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread

    type terminal = Tty.t

    type pipe =
      Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe

    type obj =
      Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj

    type okind =
      Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind

    type node =
      Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node

    type action =
      Soma_callable_e35640abdb5d3c3731c11b9cb264af8a2a48e1cf79f5a0c1f1d3a2e149909595.t

    type io =
      Soma_algebraic_4e76941405167d0e2e3b3018510f98eca07ec0401a59d2c49893cc56e29385c6.io

    type io_factory =
      Soma_callable_9385b4413fbe0e53cb1b42ed254621310217444a9b27364b5d17928c4e713866.t

    type ('p, 't, 'n, 'b, 'o, 'c, 'i, 'k, 'd, 'h) effects =
      ('p, 't, 'n, 'b, 'o, 'c, 'i, 'k, 'd, 'h) Kernel_program.NativeBindings.effects

    type run_program =
      Soma_callable_846c076692c3a7d5b8affd3331397e38d23104277b3b0f2b47814b1113752e19.t

    type process_factory =
      Soma_callable_bda84d4b2d2e6019dbbde078a48eb910e8121104b8d2dcbd1330e19eee5ecea6.t

    type thread_factory =
      Soma_callable_53f9c62e9ba4204c1abfcb2ad2e253638bfd4b533f9936b8167ccb0723f6a07b.t

    type normalize_path =
      Soma_callable_4f77bbe1bff36eaaf7c7b7ebaff2fc9602ff7330a1b5cab092fe002630ae1d16.t

    type object_factory =
      Soma_callable_f5c2df665f9a7eeca093d95cf7d5c42dd82c80958408c767c515f27402e123f4.t

    type descriptor_install =
      Soma_callable_f7a87a15cbed665a8f2deaa6f0e4ac7e40cb850bad373b40d4a1fb249d8c1a26.t

    type 'a condition = 'a Lwt_condition.t

    type connect_format =
      Soma_callable_04736b36d0ccb876d48f184bf5ee7e9e5222334334b4726c5e6308583d2c39a8.t

    type make_signature =
      (proc -> string list -> string -> (node * string) option) -> (node ->
      Uint63.t -> string Soma_handles.promise) -> (proc option -> proc) ->
      (string -> string -> string) -> (Uint63.t -> okind -> obj) -> (proc -> obj
      -> unit) -> (proc -> Uint63.t -> descriptor option) -> (obj -> unit) ->
      (unit -> guest_context) -> (proc -> Uint63.t -> guest_context -> thread) ->
      bool Soma_handles.reference -> (proc -> string list -> proc -> unit) ->
      (thread -> string -> string list -> string list -> Uint63.t
      Soma_handles.promise) Soma_handles.reference -> (proc -> Uint63.t -> unit)
      -> (Uint63.t, proc) Soma_effect.table -> (thread -> unit)
      Soma_handles.reference -> (unit -> unit) -> (unit -> unit
      Soma_handles.promise) -> (thread -> obj -> string -> Uint63.t
      Soma_handles.promise) -> (proc -> (string, ((string * string) list, (string
      list, ((unit -> string Soma_handles.promise) option, (string -> unit
      Soma_handles.promise, (string -> unit Soma_handles.promise, Uint63.t option
      Soma_handles.promise) Soma_effect.callback) Soma_effect.callback)
      Soma_effect.callback) Soma_effect.callback) Soma_effect.callback)
      Soma_effect.callback -> (Uint63.t, (Uint63.t, string Soma_handles.promise)
      Soma_effect.callback) Soma_effect.callback -> (Uint63.t, (string, unit
      Soma_handles.promise) Soma_effect.callback) Soma_effect.callback ->
      (string * string) list -> io) -> (proc -> string -> Uint63.t -> unit) ->
      (proc, thread, node, pipe, obj, guest_context, unit -> string
      Soma_handles.promise, string -> unit Soma_handles.promise, terminal, io)
      effects

    (** val make_entry : (unit, make_signature) Soma_effect.callback **)

    let make_entry = Kernel_program_root_bindings.soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_6d616b655f656e747279

    type launch_signature =
      (string -> string Soma_handles.promise) -> string -> (string -> string list
      -> string list -> (unit -> string Soma_handles.promise) -> (Uint63.t,
      string, string) Soma_effect.triple Soma_handles.promise) -> run_program

    (** val launch_entry : (unit, launch_signature) Soma_effect.callback **)

    let launch_entry = Kernel_program_root_bindings.soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_6c61756e63685f656e747279

    type program_log_signature =
      ((connect_format, unit) Soma_effect.callback -> unit) -> proc -> string
      list -> proc -> unit

    (** val program_log_entry :
        (unit, program_log_signature) Soma_effect.callback **)

    let program_log_entry = Kernel_program_root_bindings.soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_70726f6772616d5f6c6f675f656e747279

    type builtin_log_signature =
      ((connect_format, unit) Soma_effect.callback -> unit) -> proc -> string ->
      Uint63.t -> unit

    (** val builtin_log_entry :
        (unit, builtin_log_signature) Soma_effect.callback **)

    let builtin_log_entry = Kernel_program_root_bindings.soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_6275696c74696e5f6c6f675f656e747279

    type make_argument_2 = proc option -> proc

    type make_argument_3 = string -> string -> string

    type make_argument_4 = Uint63.t -> okind -> obj

    type make_argument_5 = proc -> obj -> unit

    type make_argument_9 = proc -> Uint63.t -> guest_context -> thread

    type make_argument_17 = unit -> unit Soma_handles.promise

    type make_argument_19 =
      proc -> (string, ((string * string) list, (string list, ((unit -> string
      Soma_handles.promise) option, (string -> unit Soma_handles.promise, (string
      -> unit Soma_handles.promise, Uint63.t option Soma_handles.promise)
      Soma_effect.callback) Soma_effect.callback) Soma_effect.callback)
      Soma_effect.callback) Soma_effect.callback) Soma_effect.callback ->
      (Uint63.t, (Uint63.t, string Soma_handles.promise) Soma_effect.callback)
      Soma_effect.callback -> (Uint63.t, (string, unit Soma_handles.promise)
      Soma_effect.callback) Soma_effect.callback -> (string * string) list -> io

    type providers_argument_0 = process_factory

    type providers_argument_1 = normalize_path

    type providers_argument_2 = object_factory

    type providers_argument_3 = descriptor_install

    type providers_argument_4 = thread_factory

    type providers_argument_5 = unit condition

    (** val providers_entry :
        (unit, providers_argument_0 -> providers_argument_1 ->
        providers_argument_2 -> providers_argument_3 -> providers_argument_4 ->
        providers_argument_5 ->
        make_argument_2 * (make_argument_3 * (make_argument_4 * (make_argument_5 * (make_argument_9 * make_argument_17)))))
        Soma_effect.callback **)

    let providers_entry = Kernel_program_root_bindings.soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_70726f7669646572735f656e747279

    type factory_argument_0 = io_factory

    type factory_argument_1 = action Soma_handles.reference

    (** val factory_entry :
        (unit, factory_argument_0 -> factory_argument_1 -> make_argument_19)
        Soma_effect.callback **)

    let factory_entry = Kernel_program_root_bindings.soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_666163746f72795f656e747279

    type process_type = process_factory

    (** val process_value : (unit, process_type) Soma_effect.callback **)

    let process_value = Kernel_program_root_bindings.soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_70726f636573735f76616c7565

    type normalize_type = normalize_path

    (** val normalize_value : (unit, normalize_type) Soma_effect.callback **)

    let normalize_value = Kernel_program_root_bindings.soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_6e6f726d616c697a655f76616c7565

    type object_type = object_factory

    (** val object_value : (unit, object_type) Soma_effect.callback **)

    let object_value = Kernel_program_root_bindings.soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_6f626a6563745f76616c7565

    type install_type = descriptor_install

    (** val install_value : (unit, install_type) Soma_effect.callback **)

    let install_value = Kernel_program_root_bindings.soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_696e7374616c6c5f76616c7565

    type thread_type = thread_factory

    (** val thread_value : (unit, thread_type) Soma_effect.callback **)

    let thread_value = Kernel_program_root_bindings.soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_7468726561645f76616c7565

    type changed_type = unit condition

    (** val changed_value : (unit, changed_type) Soma_effect.callback **)

    let changed_value = Kernel_program_root_bindings.soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_6368616e6765645f76616c7565

    type find_type = proc -> string list -> string -> (node * string) option

    (** val find_value : (unit, find_type) Soma_effect.callback **)

    let find_value = Kernel_program_root_bindings.soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_66696e645f76616c7565

    type head_type = node -> Uint63.t -> string Soma_handles.promise

    (** val head_value : (unit, head_type) Soma_effect.callback **)

    let head_value = Kernel_program_root_bindings.soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_686561645f76616c7565

    type get_fd_type = proc -> Uint63.t -> descriptor option

    (** val get_fd_value : (unit, get_fd_type) Soma_effect.callback **)

    let get_fd_value = Kernel_program_root_bindings.soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_6765745f66645f76616c7565

    type open_type = obj -> unit

    (** val open_value : (unit, open_type) Soma_effect.callback **)

    let open_value = Kernel_program_root_bindings.soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_6f70656e5f76616c7565

    type context_type = unit -> guest_context

    (** val context_value : (unit, context_type) Soma_effect.callback **)

    let context_value = Kernel_program_root_bindings.soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_636f6e746578745f76616c7565

    type trace_type = bool Soma_handles.reference

    (** val trace_value : (unit, trace_type) Soma_effect.callback **)

    let trace_value = Kernel_program_root_bindings.soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_74726163655f76616c7565

    type exec_type =
      (thread -> string -> string list -> string list -> Uint63.t
      Soma_handles.promise) Soma_handles.reference

    (** val exec_value : (unit, exec_type) Soma_effect.callback **)

    let exec_value = Kernel_program_root_bindings.soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_657865635f76616c7565

    type exit_type = proc -> Uint63.t -> unit

    (** val exit_value : (unit, exit_type) Soma_effect.callback **)

    let exit_value = Kernel_program_root_bindings.soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_657869745f76616c7565

    type registry_type = (Uint63.t, proc) Soma_effect.table

    (** val registry_value : (unit, registry_type) Soma_effect.callback **)

    let registry_value = Kernel_program_root_bindings.soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_72656769737472795f76616c7565

    type spawn_type = (thread -> unit) Soma_handles.reference

    (** val spawn_value : (unit, spawn_type) Soma_effect.callback **)

    let spawn_value = Kernel_program_root_bindings.soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_737061776e5f76616c7565

    type notify_type = unit -> unit

    (** val notify_value : (unit, notify_type) Soma_effect.callback **)

    let notify_value = Kernel_program_root_bindings.soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_6e6f746966795f76616c7565

    type write_type = thread -> obj -> string -> Uint63.t Soma_handles.promise

    (** val write_value : (unit, write_type) Soma_effect.callback **)

    let write_value = Kernel_program_root_bindings.soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_77726974655f76616c7565

    type io_type = io_factory

    (** val io_value : (unit, io_type) Soma_effect.callback **)

    let io_value = Kernel_program_root_bindings.soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_696f5f76616c7565

    type hooks_type = action Soma_handles.reference

    (** val hooks_value : (unit, hooks_type) Soma_effect.callback **)

    let hooks_value = Kernel_program_root_bindings.soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_686f6f6b735f76616c7565

    type program_logger_type = (connect_format, unit) Soma_effect.callback -> unit

    (** val program_logger_value :
        (unit, program_logger_type) Soma_effect.callback **)

    let program_logger_value = Kernel_program_root_bindings.soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_70726f6772616d5f6c6f676765725f76616c7565

    type builtin_logger_type = (connect_format, unit) Soma_effect.callback -> unit

    (** val builtin_logger_value :
        (unit, builtin_logger_type) Soma_effect.callback **)

    let builtin_logger_value = Kernel_program_root_bindings.soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_6275696c74696e5f6c6f676765725f76616c7565

    type return_type = string -> string Soma_handles.promise

    (** val return_value : (unit, return_type) Soma_effect.callback **)

    let return_value = Kernel_program_root_bindings.soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_72657475726e5f76616c7565

    type effects_type =
      (proc, thread, node, pipe, obj, guest_context, unit -> string
      Soma_handles.promise, string -> unit Soma_handles.promise, terminal, io)
      effects

    type ('p, 't, 'n, 'b, 'o, 'c, 'i, 'k, 'd, 'h, 'a) action0 =
      ('p, 't, 'n, 'b, 'o, 'c, 'i, 'k, 'd, 'h, 'a) Kernel_program.program_action

    (** val construct_spawn :
        (unit, proc -> string -> (string * string) list -> string list -> (unit
        -> string Soma_handles.promise) option -> (string -> unit
        Soma_handles.promise) -> (string -> unit Soma_handles.promise) -> (proc,
        thread, node, pipe, obj, guest_context, unit -> string
        Soma_handles.promise, string -> unit Soma_handles.promise, terminal, io,
        Uint63.t option) action0) Soma_effect.callback **)

    let construct_spawn = Kernel_program_root_bindings.soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_636f6e7374727563745f737061776e

    (** val perform_entry :
        (unit, effects_type -> (proc, thread, node, pipe, obj, guest_context,
        unit -> string Soma_handles.promise, string -> unit Soma_handles.promise,
        terminal, io, Uint63.t option) action0 -> Uint63.t option
        Soma_handles.promise) Soma_effect.callback **)

    let perform_entry = Kernel_program_root_bindings.soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_706572666f726d5f656e747279

    (** val run_entry :
        (unit, effects_type -> string -> string list -> string list -> (unit ->
        string Soma_handles.promise) -> (Uint63.t, string, string)
        Soma_effect.triple Soma_handles.promise) Soma_effect.callback **)

    let run_entry = Kernel_program_root_bindings.soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_72756e5f656e747279

    (** val builtin_entry :
        (unit, effects_type -> proc -> guest_context -> string -> string list ->
        string list -> unit) Soma_effect.callback **)

    let builtin_entry = Kernel_program_root_bindings.soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_6275696c74696e5f656e747279

    type public_spawn =
      Soma_callable_214d9756f15d81b3177b1936fbf15ac1e390537d6e39af6aff2474676d5c250c.t

    (** val label_public_spawn :
        (proc -> string -> (string * string) list -> string list -> (unit ->
        string Soma_handles.promise) option -> (string -> unit
        Soma_handles.promise) -> (string -> unit Soma_handles.promise) ->
        Uint63.t option Soma_handles.promise, public_spawn) Soma_effect.callback **)

    let label_public_spawn = Kernel_program_root_bindings.soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_6c6162656c5f7075626c69635f737061776e

    (** val borrow_context :
        (unit, Uint63.t -> guest_context) Soma_effect.callback **)

    let borrow_context = Kernel_program_root_bindings.soma_native_6b65726e656c5f70726f6772616d5f726f6f745f7072696d697469766573_626f72726f775f636f6e74657874

    (** val body :
        ((proc, thread, node, pipe, obj, guest_context, unit -> string
        Soma_handles.promise, string -> unit Soma_handles.promise, terminal, io)
        effects * (public_spawn * (run_program * (proc -> string -> string list
        -> string list -> unit)))) Soma_effect.entry **)

    let body =
      Soma_effect.export (Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic make_entry), (Obj.magic ()))), (fun make_entry0 ->
        Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic providers_entry), (Obj.magic ()))), (fun providers_entry0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic factory_entry),
        (Obj.magic ()))), (fun factory_entry0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic launch_entry), (Obj.magic ()))),
        (fun launch_entry0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic program_log_entry), (Obj.magic ()))),
        (fun program_log_entry0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic builtin_log_entry), (Obj.magic ()))),
        (fun builtin_log_entry0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic process_value), (Obj.magic ()))), (fun process_value0 ->
        Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic normalize_value), (Obj.magic ()))), (fun normalize_value0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic object_value),
        (Obj.magic ()))), (fun object_value0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic install_value), (Obj.magic ()))),
        (fun install_value0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic thread_value), (Obj.magic ()))), (fun thread_value0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic changed_value),
        (Obj.magic ()))), (fun changed_value0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic find_value), (Obj.magic ()))),
        (fun find_value0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic head_value), (Obj.magic ()))), (fun head_value0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic get_fd_value),
        (Obj.magic ()))), (fun get_fd_value0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic open_value), (Obj.magic ()))),
        (fun open_value0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic context_value), (Obj.magic ()))), (fun context_value0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic trace_value),
        (Obj.magic ()))), (fun trace_value0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic exec_value), (Obj.magic ()))),
        (fun exec_value0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic exit_value), (Obj.magic ()))), (fun exit_value0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic registry_value),
        (Obj.magic ()))), (fun registry_value0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic spawn_value), (Obj.magic ()))),
        (fun spawn_value0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic notify_value), (Obj.magic ()))), (fun notify_value0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic write_value),
        (Obj.magic ()))), (fun write_value0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic io_value), (Obj.magic ()))),
        (fun io_value0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic hooks_value), (Obj.magic ()))), (fun hooks_value0 ->
        Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic program_logger_value), (Obj.magic ()))),
        (fun program_logger_value0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic builtin_logger_value),
        (Obj.magic ()))), (fun builtin_logger_value0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic return_value), (Obj.magic ()))),
        (fun return_value0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic construct_spawn), (Obj.magic ()))), (fun construct_spawn0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic perform_entry),
        (Obj.magic ()))), (fun perform_entry0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic run_entry), (Obj.magic ()))),
        (fun run_entry0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic builtin_entry), (Obj.magic ()))), (fun builtin_entry0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic borrow_context),
        (Obj.magic ()))), (fun borrow_context0 ->
        let (process, p) =
          Obj.magic providers_entry0 process_value0 normalize_value0
            object_value0 install_value0 thread_value0 changed_value0
        in
        let (normalize, p0) = p in
        let (object_, p1) = p0 in
        let (install, p2) = p1 in
        let (thread0, wait) = p2 in
        let log_builtin = Obj.magic builtin_log_entry0 builtin_logger_value0 in
        let shell = Obj.magic factory_entry0 io_value0 hooks_value0 in
        let log_program = Obj.magic program_log_entry0 program_logger_value0 in
        let effects0 =
          Obj.magic make_entry0 find_value0 head_value0 process normalize object_
            install get_fd_value0 open_value0 context_value0 thread0 trace_value0
            log_program exec_value0 exit_value0 registry_value0 spawn_value0
            notify_value0 wait write_value0 shell log_builtin
        in
        Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic label_public_spawn),
        (Obj.magic (fun parent cwd env argv input out err ->
          Obj.magic perform_entry0 effects0
            (Obj.magic construct_spawn0 parent cwd env argv input out err))))),
        (fun spawn ->
        let run =
          Obj.magic launch_entry0 return_value0 "" (Obj.magic run_entry0 effects0)
        in
        let builtin = fun parent name argv env ->
          Obj.magic builtin_entry0 effects0 parent
            (Obj.magic borrow_context0 (Uint63.of_int (0))) name argv env
        in
        Soma_effect.return (effects0, ((Obj.magic spawn), (run, builtin))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))

    (** val soma_main :
        unit -> ((proc, thread, node, pipe, obj, guest_context, unit -> string
        Soma_handles.promise, string -> unit Soma_handles.promise, terminal, io)
        effects * (public_spawn * (run_program * (proc -> string -> string list
        -> string list -> unit)))) Soma_effect.entry **)

    let soma_main _ =
      body

  end in
  Checked.body
(* END SOMA GENERATED KERNEL PROGRAM ASSEMBLY *)

(* BEGIN SOMA GENERATED KERNEL EXEC CLONE ASSEMBLY *)
let (exec_effects, (do_execve, (clone_effects, do_clone))) =
  let module Checked : sig
    (* Generated from soma/kernel_exec_clone_root.soma and its checked .exp; do not edit. *)

    type __ = Obj.t


    val __soma_brand_unit0 : < >


    val __soma_brand_bool : < >


    val __soma_brand_nat : < >


    val __soma_brand_option : < >


    val __soma_brand_prod : < >


    val __soma_brand_list : < >


    val __soma_brand_promise : < >


    val __soma_brand_deferred : < >


    val __soma_brand_reference : < >


    val __soma_brand_exception_value : < >


    val __soma_brand_ascii : < >


    val __soma_brand_string : < >


    val __soma_brand_callback : < >


    val __soma_brand_vector : < >


    val __soma_brand_text_buffer : < >


    val __soma_brand_table : < >


    val __soma_brand_progress : < >


    val __soma_brand_program : < >
    val __soma_brand_entry : < >

    type guest_space = Guest.space

    type guest_context = Guest.ctx

    type descriptor = Kernel_objects.Layout.fd

    type 't wakeup = 't Lwt.u

    type proc =
      Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc

    type thread =
      Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread

    type flow = Net.flow

    type pipe =
      Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe

    type obj =
      Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj

    type sock =
      Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock

    type node =
      Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node

    type image =
      Soma_algebraic_d3bc253d5da62afacf8ae0e9873d8741226c7f440c67c7032bb363a7ad34c1c7.image

    type claim =
      Soma_callable_5b9a7bc6bd888955083cc45231ee407b6c8a77237c3dd88bd9fbf2cb8eb58429.t

    type load =
      Soma_callable_607c747f1c4579ff23eb2b46e5acb3b51d6607b826eb0c74c40aa1b53e7c8cc6.t

    type setup_stack =
      Soma_callable_911f88cee247fb7d55abd20e688a36b6ead7a9a96502f816bc13fee22df8613b.t

    type lookup =
      Soma_callable_4204a9985bd8158492e8121f0e454b05efc18c387fe2ea1a597626f79216cf79.t

    type process_factory =
      Soma_callable_bda84d4b2d2e6019dbbde078a48eb910e8121104b8d2dcbd1330e19eee5ecea6.t

    type thread_factory =
      Soma_callable_53f9c62e9ba4204c1abfcb2ad2e253638bfd4b533f9936b8167ccb0723f6a07b.t

    type ('p, 'n) search = ('p, 'n) Kernel_exec.SearchBindings.effects

    type ('p, 't, 'n, 'i) effects =
      ('p, 't, 'n, 'i) Kernel_exec.NativeBindings.effects

    type ('p, 't, 'c, 'q, 'w) effects0 = ('p, 't, 'c, 'q, 'w) Kernel_clone.effects

    type exec_format =
      Soma_callable_b5a84e1d79fc47cef6d9adbb40664ab3b387eed8e1eb1d0da075e89d846b33bc.t

    type exec_signature =
      (proc, node) search -> int -> int -> int -> int -> (node -> string option)
      -> (proc -> unit) -> (proc -> unit) -> (proc -> string -> string list ->
      string list -> unit) -> (node -> int -> string Soma_handles.promise) ->
      (proc -> unit) -> (proc -> unit) -> ((unit, Uint63.t Soma_handles.promise)
      Soma_effect.callback -> Uint63.t Soma_handles.promise) -> (proc -> node ->
      image Soma_handles.promise) -> (proc -> Uint63.t -> Uint63.t -> unit) ->
      (image -> string list -> string list -> string ->
      Uint63.t * (Uint63.t * Uint63.t)) -> (Uint63.t -> Uint63.t option) ->
      (Uint63.t -> string -> unit) -> (unit -> unit) -> (thread -> int ->
      Uint63.t -> unit) -> (string -> string -> unit) -> (proc, thread, node,
      image) effects

    val exec_entry : (unit, exec_signature) Soma_effect.callback

    type elf_signature =
      load -> lookup -> setup_stack -> (proc -> claim) -> (proc -> node -> image
      Soma_handles.promise) * (image -> string list -> string list -> string ->
      Uint63.t * (Uint63.t * Uint63.t))

    val elf_entry : (unit, elf_signature) Soma_effect.callback

    type clone_signature =
      (guest_context -> guest_context) -> (guest_context -> int -> Uint63.t ->
      unit) -> (proc -> Uint63.t option -> guest_context -> thread) -> (thread ->
      unit) Soma_handles.reference -> (proc -> proc) -> (proc -> Uint63.t ->
      descriptor -> unit) -> (proc -> proc -> bool) -> (guest_context -> int ->
      Uint63.t) -> (proc, thread, guest_context, unit Soma_handles.promise, unit
      wakeup) effects0

    val clone_entry : (unit, clone_signature) Soma_effect.callback

    type warn_signature =
      ((exec_format, unit) Soma_effect.callback -> unit) -> string -> string ->
      unit

    val warn_entry : (unit, warn_signature) Soma_effect.callback

    type search_type = (proc, node) search

    val search_value : (unit, search_type) Soma_effect.callback

    type sp_type = int

    val sp_value : (unit, sp_type) Soma_effect.callback

    type pc_type = int

    val pc_value : (unit, pc_type) Soma_effect.callback

    type pstate_type = int

    val pstate_value : (unit, pstate_type) Soma_effect.callback

    type tls_type = int

    val tls_value : (unit, tls_type) Soma_effect.callback

    type builtin_type = node -> string option

    val builtin_value : (unit, builtin_type) Soma_effect.callback

    type close_type = proc -> unit

    val close_value : (unit, close_type) Soma_effect.callback

    type release_type = proc -> unit

    val release_value : (unit, release_type) Soma_effect.callback

    type run_builtin_type = proc -> string -> string list -> string list -> unit

    val run_builtin_value : (unit, run_builtin_type) Soma_effect.callback

    type head_type = node -> int -> string Soma_handles.promise

    val head_value : (unit, head_type) Soma_effect.callback

    type leave_type = proc -> unit

    val leave_value : (unit, leave_type) Soma_effect.callback

    type drop_type = proc -> unit

    val drop_value : (unit, drop_type) Soma_effect.callback

    type map_type = proc -> Uint63.t -> Uint63.t -> unit

    val map_value : (unit, map_type) Soma_effect.callback

    type allocator =
      Soma_callable_8640cfbe66dcecaa07de1f00080315b3f8983589e8da873d27a5270dceca8684.t

    val allocate_value : (unit, allocator) Soma_effect.callback

    val invoke_allocate :
      (unit, allocator -> Uint63.t option -> Uint63.t -> Uint63.t option)
      Soma_effect.callback

    type poke_type = Uint63.t -> string -> unit

    val poke_value : (unit, poke_type) Soma_effect.callback

    type sync_type = unit -> unit

    val sync_value : (unit, sync_type) Soma_effect.callback

    type register_type = thread -> int -> Uint63.t -> unit

    val register_value : (unit, register_type) Soma_effect.callback

    type logger_type = (exec_format, unit) Soma_effect.callback -> unit

    val logger_value : (unit, logger_type) Soma_effect.callback

    type load_type = load

    val load_value : (unit, load_type) Soma_effect.callback

    type lookup_type = lookup

    val lookup_value : (unit, lookup_type) Soma_effect.callback

    type stack_type = setup_stack

    val stack_value : (unit, stack_type) Soma_effect.callback

    type claim_type = proc -> claim

    val claim_value : (unit, claim_type) Soma_effect.callback

    type copy_context_type = guest_context -> guest_context

    val copy_context_value : (unit, copy_context_type) Soma_effect.callback

    type set_context_type = guest_context -> int -> Uint63.t -> unit

    val set_context_value : (unit, set_context_type) Soma_effect.callback

    type spawn_type = (thread -> unit) Soma_handles.reference

    val spawn_value : (unit, spawn_type) Soma_effect.callback

    type read_context_type = guest_context -> int -> Uint63.t

    val read_context_value : (unit, read_context_type) Soma_effect.callback

    val scope_value :
      (unit, guest_space option -> (unit, Uint63.t Soma_handles.promise)
      Soma_effect.callback -> Uint63.t Soma_handles.promise) Soma_effect.callback

    val thread_value : (unit, thread_factory) Soma_effect.callback

    val process_value : (unit, process_factory) Soma_effect.callback

    val invoke_thread :
      (unit, thread_factory -> Uint63.t option -> proc -> guest_context ->
      thread) Soma_effect.callback

    val invoke_process :
      (unit, process_factory -> proc option -> unit -> proc) Soma_effect.callback

    type cow_factory =
      Soma_callable_41b35cf017f120d7e5ebd0922e97c0b5caecaa866e407d368577665c383d0da5.t

    val cow_value : (unit, cow_factory) Soma_effect.callback

    val invoke_cow :
      (unit, cow_factory -> proc -> proc -> bool) Soma_effect.callback

    type ('f, 'o, 'p, 's, 'v) descriptor_effects =
      ('f, 'o, 'p, 's, 'v) Kernel_descriptor.effects

    type ('f, 'o, 'p, 's, 'v, 'a) descriptor_action =
      ('f, 'o, 'p, 's, 'v, 'a) Kernel_descriptor.descriptor_action

    type fd_factory =
      Soma_callable_f4dc48bc06f64a90b6470f7e8f89a4212a230909e38a073fcf34ba13b474cccc.t

    val fd_value : (unit, fd_factory) Soma_effect.callback

    val invoke_fd :
      (unit, fd_factory -> (int -> Uint63.t) option -> proc -> (descriptor, obj,
      pipe, sock, flow) descriptor_effects) Soma_effect.callback

    val descriptor_copy :
      (unit, Uint63.t -> descriptor -> (descriptor, obj, pipe, sock, flow, unit)
      descriptor_action) Soma_effect.callback

    val descriptor_perform :
      (unit, (descriptor, obj, pipe, sock, flow) descriptor_effects ->
      (descriptor, obj, pipe, sock, flow, unit) descriptor_action -> unit)
      Soma_effect.callback

    type exec_type = (proc, thread, node, image) effects

    type clone_type =
      (proc, thread, guest_context, unit Soma_handles.promise, unit wakeup)
      effects0

    val execute_entry :
      (unit, exec_type -> thread -> string -> string list -> string list ->
      Uint63.t Soma_handles.promise) Soma_effect.callback

    val launch_entry :
      (unit, clone_type -> int -> int -> thread -> Uint63.t -> Uint63.t ->
      Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t Soma_handles.promise)
      Soma_effect.callback

    val body :
      ((proc, thread, node, image) effects * ((thread -> string -> string list ->
      string list -> Uint63.t Soma_handles.promise) * ((proc, thread,
      guest_context, unit Soma_handles.promise, unit wakeup) effects0 * (thread
      -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t
      Soma_handles.promise)))) Soma_effect.entry

    val soma_main :
      unit -> ((proc, thread, node, image) effects * ((thread -> string -> string
      list -> string list -> Uint63.t Soma_handles.promise) * ((proc, thread,
      guest_context, unit Soma_handles.promise, unit wakeup) effects0 * (thread
      -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t
      Soma_handles.promise)))) Soma_effect.entry

  end = struct
    module Kernel_exec_clone_root_bindings = struct
      (* Generated by Soma (toplevel/somaOcamlBindings.ml). *)
      (* Each value that a .definition declares, at its declared type. *)

      (* native vfs_storage_native.make_mem *)
      let soma_native_7666735f73746f726167655f6e6174697665_6d616b655f6d656d : ((Bytes.t) * (Uint63.t)) -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.data) =
        fun (a0, a1) -> Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.Mem { b = a0; size = a1 }

      (* native vfs_storage_native.make_error *)
      let soma_native_7666735f73746f726167655f6e6174697665_6d616b655f6572726f72 : (Uint63.t) -> (Soma_handles.exception_value) =
        fun a0 -> Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.Err a0

      (* native vfs_storage_native.raw_node *)
      let soma_native_7666735f73746f726167655f6e6174697665_7261775f6e6f6465 : (unit) -> (Uint63.t Soma_handles.reference -> Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.kind -> Uint63.t -> float -> Uint63.t -> Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node) =
        fun a0 -> (fun p0 p1 p2 p3 p4 -> ({ Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.ino = !p0; Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.kind = p1; Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.mode = p2; Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.mtime = p3; Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.nlink = p4 } : Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node))

      (* native vfs_storage_native.classify_error *)
      let soma_native_7666735f73746f726167655f6e6174697665_636c6173736966795f6572726f72 : (Soma_handles.exception_value) -> (Uint63.t option) =
        fun a0 -> match a0 with Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.Err p0 -> Some (p0) | _ -> None

      (* native vfs_storage_native.make_file *)
      let soma_native_7666735f73746f726167655f6e6174697665_6d616b655f66696c65 : (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.data) -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.kind) =
        fun a0 -> Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.File { data = a0 }

      (* native kernel_runtime_logging_primitives.thread_owner *)
      let soma_native_6b65726e656c5f72756e74696d655f6c6f6767696e675f7072696d697469766573_7468726561645f6f776e6572 : (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) =
        fun a0 -> a0.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc

      (* native kernel_runtime_logging_primitives.proc_state *)
      let soma_native_6b65726e656c5f72756e74696d655f6c6f6767696e675f7072696d697469766573_70726f635f7374617465 : (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> a0.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.process_state

      (* native kernel_runtime_logging_primitives.print_result *)
      let soma_native_6b65726e656c5f72756e74696d655f6c6f6767696e675f7072696d697469766573_7072696e745f726573756c74 : ((Soma_callable_d9797b88b38862c72276d20adfa0d8a5240aa2d7749012812ace898ba2a6d1f5.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * (Uint63.t)))))))) -> (unit) =
        fun (a0, (a1, (a2, (a3, (a4, (a5, (a6, a7))))))) -> Fun.id a0 "[%d/%d] sys %d(%#x, %#x, %#x) = %d" a1 a2 a3 a4 a5 a6 a7

      (* native kernel_runtime_logging_primitives.print_signal *)
      let soma_native_6b65726e656c5f72756e74696d655f6c6f6767696e675f7072696d697469766573_7072696e745f7369676e616c : ((Soma_callable_4fbe656905574fb0df586d72305e649b87314bc840afa9315f4915a755d3afaf.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * (Uint63.t)))))) -> (unit) =
        fun (a0, (a1, (a2, (a3, (a4, a5))))) -> Fun.id a0 "[%d/%d] signal %d at pc=%#x addr=%#x" a1 a2 a3 a4 a5

      (* native kernel_runtime_logging_primitives.process_id *)
      let soma_native_6b65726e656c5f72756e74696d655f6c6f6767696e675f7072696d697469766573_70726f636573735f6964 : (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) -> (Uint63.t) =
        fun a0 -> Kernel_process.read_pid a0

      (* native kernel_runtime_logging_primitives.format_console *)
      let soma_native_6b65726e656c5f72756e74696d655f6c6f6767696e675f7072696d697469766573_666f726d61745f636f6e736f6c65 : ((string) * ((Uint63.t) * (string))) -> (string) =
        fun (a0, (a1, a2)) -> Printf.sprintf "%s[kykeon] guest killed by signal %d; see log above%s" a0 a1 a2

      (* native kernel_runtime_logging_primitives.thread_id *)
      let soma_native_6b65726e656c5f72756e74696d655f6c6f6767696e675f7072696d697469766573_7468726561645f6964 : (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) -> (Uint63.t) =
        fun a0 -> a0.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.tid

      (* native kernel_runtime_logging_primitives.print_dump *)
      let soma_native_6b65726e656c5f72756e74696d655f6c6f6767696e675f7072696d697469766573_7072696e745f64756d70 : ((Soma_callable_9ee31bf6db74ea3f9fadda3e7e74e5184f590c4b7c17f2d52aff51f53c051b15.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * (Uint63.t))))))))))) -> (unit) =
        fun (a0, (a1, (a2, (a3, (a4, (a5, (a6, (a7, (a8, (a9, a10)))))))))) -> Fun.id a0 "[%d/%d] fault: esr=%#x far=%#x pc=%#x sp=%#x lr=%#x x0=%#x x1=%#x x2=%#x" a1 a2 a3 a4 a5 a6 a7 a8 a9 a10

      (* native kernel_runtime_logging_primitives.explain *)
      let soma_native_6b65726e656c5f72756e74696d655f6c6f6767696e675f7072696d697469766573_6578706c61696e : (Soma_handles.exception_value) -> (string) =
        fun a0 -> Printexc.to_string a0

      (* native kernel_runtime_logging_primitives.print_block *)
      let soma_native_6b65726e656c5f72756e74696d655f6c6f6767696e675f7072696d697469766573_7072696e745f626c6f636b : ((Soma_callable_cf2467c4272ef4d24b6405ab8fcb4a845da3443426e6f3b8e1d1babdb1606d43.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * (Uint63.t))))))) -> (unit) =
        fun (a0, (a1, (a2, (a3, (a4, (a5, a6)))))) -> Fun.id a0 "[%d/%d] blocks in sys %d(%#x, %#x, %#x)" a1 a2 a3 a4 a5 a6

      (* native kernel_runtime_logging_primitives.print_error *)
      let soma_native_6b65726e656c5f72756e74696d655f6c6f6767696e675f7072696d697469766573_7072696e745f6572726f72 : ((Soma_callable_52216d5cfb6c600307e02a23e33b79007730fd7cef643e44e5c362ba722ce224.t) * ((Uint63.t) * ((Uint63.t) * (string)))) -> (unit) =
        fun (a0, (a1, (a2, a3))) -> Fun.id a0 "[%d] syscall %d raised %s" a1 a2 a3

      (* native kernel_program_labels.new_process *)
      let soma_native_6b65726e656c5f70726f6772616d5f6c6162656c73_6e65775f70726f63657373 : ((Soma_callable_bda84d4b2d2e6019dbbde078a48eb910e8121104b8d2dcbd1330e19eee5ecea6.t) * ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc option) * (unit))) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) =
        fun (a0, (a1, a2)) -> a0 ?parent:a1 a2

      (* native kernel_program_labels.new_object *)
      let soma_native_6b65726e656c5f70726f6772616d5f6c6162656c73_6e65775f6f626a656374 : ((Soma_callable_f5c2df665f9a7eeca093d95cf7d5c42dd82c80958408c767c515f27402e123f4.t) * ((Uint63.t option) * ((string option) * (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind)))) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj) =
        fun (a0, (a1, (a2, a3))) -> a0 ?fl:a1 ?path:a2 a3

      (* native kernel_program_labels.new_thread *)
      let soma_native_6b65726e656c5f70726f6772616d5f6c6162656c73_6e65775f746872656164 : ((Soma_callable_53f9c62e9ba4204c1abfcb2ad2e253638bfd4b533f9936b8167ccb0723f6a07b.t) * ((Uint63.t option) * ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) * (Guest.ctx)))) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) =
        fun (a0, (a1, (a2, a3))) -> a0 ?tid:a1 a2 a3

      (* native kernel_program_labels.await *)
      let soma_native_6b65726e656c5f70726f6772616d5f6c6162656c73_6177616974 : (unit) -> (Soma_callable_11a0a80248654eb715c2792cd828dead1dade3dc536f87609b9205b524deeb98.t) =
        fun a0 -> Lwt_condition.wait

      (* native kernel_program_labels.await_no_mutex *)
      let soma_native_6b65726e656c5f70726f6772616d5f6c6162656c73_61776169745f6e6f5f6d75746578 : ((Soma_callable_11a0a80248654eb715c2792cd828dead1dade3dc536f87609b9205b524deeb98.t) * ((Lwt_mutex.t option) * ((unit) Lwt_condition.t))) -> (unit Soma_handles.promise) =
        fun (a0, (a1, a2)) -> a0 ?mutex:a1 a2

      (* native kernel_program_labels.normalize *)
      let soma_native_6b65726e656c5f70726f6772616d5f6c6162656c73_6e6f726d616c697a65 : ((Soma_callable_4f77bbe1bff36eaaf7c7b7ebaff2fc9602ff7330a1b5cab092fe002630ae1d16.t) * ((string) * (string))) -> (string) =
        fun (a0, (a1, a2)) -> a0 ~cwd:a1 a2

      (* native kernel_program_labels.put_descriptor *)
      let soma_native_6b65726e656c5f70726f6772616d5f6c6162656c73_7075745f64657363726970746f72 : ((Soma_callable_f7a87a15cbed665a8f2deaa6f0e4ac7e40cb850bad373b40d4a1fb249d8c1a26.t) * ((bool option) * ((Uint63.t option) * ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) * (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj))))) -> (Uint63.t) =
        fun (a0, (a1, (a2, (a3, a4)))) -> a0 ?cloexec:a1 ?min:a2 a3 a4

      (* native kernel_proc_layout_native.read_process_state *)
      let soma_native_6b65726e656c5f70726f635f6c61796f75745f6e6174697665_726561645f70726f636573735f7374617465 : (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> a0.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.process_state

      (* native kernel_proc_layout_native.read_owned_span *)
      let soma_native_6b65726e656c5f70726f635f6c61796f75745f6e6174697665_726561645f6f776e65645f7370616e : (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) -> (((Uint63.t * Uint63.t) * Uint63.t) option) =
        fun a0 -> a0.Kernel_process.proc_owned_space

      (* native kernel_objects_native.null_object *)
      let soma_native_6b65726e656c5f6f626a656374735f6e6174697665_6e756c6c5f6f626a656374 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind) =
        fun a0 -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Null

      (* native kernel_exec_provider_primitives.bad_elf *)
      let soma_native_6b65726e656c5f657865635f70726f76696465725f7072696d697469766573_6261645f656c66 : (Soma_handles.exception_value) -> (string option) =
        fun a0 -> match a0 with Elf.Bad p0 -> Some (p0) | _ -> None

      (* native kernel_exec_provider_primitives.bad_vfs *)
      let soma_native_6b65726e656c5f657865635f70726f76696465725f7072696d697469766573_6261645f766673 : (Soma_handles.exception_value) -> (Uint63.t option) =
        fun a0 -> match a0 with Vfs.Err p0 -> Some (p0) | _ -> None

      (* native kernel_exec_provider_primitives.builtin *)
      let soma_native_6b65726e656c5f657865635f70726f76696465725f7072696d697469766573_6275696c74696e : (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.kind) -> (string option) =
        fun a0 -> match a0 with Vfs.Builtin p0 -> Some (p0) | _ -> None

      (* native kernel_exec_provider_primitives.collect *)
      let soma_native_6b65726e656c5f657865635f70726f76696465725f7072696d697469766573_636f6c6c656374 : (unit) -> (((Uint63.t * Uint63.t * bool) -> (Uint63.t * Uint63.t)) -> (Uint63.t * Uint63.t * bool) list -> (Uint63.t * Uint63.t) list) =
        fun a0 -> List.map

      (* native kernel_exec_provider_primitives.project_image *)
      let soma_native_6b65726e656c5f657865635f70726f76696465725f7072696d697469766573_70726f6a6563745f696d616765 : (unit) -> ((Uint63.t * Uint63.t) list -> (Uint63.t * Uint63.t) list -> Uint63.t -> Uint63.t -> Kernel_exec.image_view) =
        fun a0 -> (fun p0 p1 p2 p3 -> ({ Kernel_exec.exec_maps = p0; Kernel_exec.exec_fixed = p1; Kernel_exec.exec_break = p2; Kernel_exec.exec_entry = p3 } : Kernel_exec.image_view))

      (* native kernel_exec_provider_primitives.same_thread *)
      let soma_native_6b65726e656c5f657865635f70726f76696465725f7072696d697469766573_73616d655f746872656164 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> bool) =
        fun a0 -> Stdlib.( == )

      (* native kernel_exec_provider_primitives.with_cmdline *)
      let soma_native_6b65726e656c5f657865635f70726f76696465725f7072696d697469766573_776974685f636d646c696e65 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> string list -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> Kernel_process.with_cmdline

      (* native kernel_exec_provider_primitives.brk_read *)
      let soma_native_6b65726e656c5f657865635f70726f76696465725f7072696d697469766573_62726b5f72656164 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Uint63.t) =
        fun a0 -> Kernel_process.read_brk_lo

      (* native kernel_exec_provider_primitives.image_maps *)
      let soma_native_6b65726e656c5f657865635f70726f76696465725f7072696d697469766573_696d6167655f6d617073 : (unit) -> (Soma_algebraic_d3bc253d5da62afacf8ae0e9873d8741226c7f440c67c7032bb363a7ad34c1c7.image -> (Uint63.t * Uint63.t) list) =
        fun a0 -> (fun (record : Soma_algebraic_d3bc253d5da62afacf8ae0e9873d8741226c7f440c67c7032bb363a7ad34c1c7.image) -> record.Soma_algebraic_d3bc253d5da62afacf8ae0e9873d8741226c7f440c67c7032bb363a7ad34c1c7.maps)

      (* native kernel_exec_provider_primitives.install_callback *)
      let soma_native_6b65726e656c5f657865635f70726f76696465725f7072696d697469766573_696e7374616c6c5f63616c6c6261636b : 'a 'b. (unit) -> (('a, 'b) Soma_effect.callback -> 'a -> 'b) =
        fun a0 -> Fun.id

      (* native kernel_exec_provider_primitives.with_file_maps *)
      let soma_native_6b65726e656c5f657865635f70726f76696465725f7072696d697469766573_776974685f66696c655f6d617073 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> (Uint63.t * Uint63.t) list -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> Kernel_process.with_fmaps

      (* native kernel_exec_provider_primitives.read_state *)
      let soma_native_6b65726e656c5f657865635f70726f76696465725f7072696d697469766573_726561645f7374617465 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> (fun (record : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) -> record.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.process_state)

      (* native kernel_exec_provider_primitives.node_kind *)
      let soma_native_6b65726e656c5f657865635f70726f76696465725f7072696d697469766573_6e6f64655f6b696e64 : (unit) -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node -> Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.kind) =
        fun a0 -> (fun (record : Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node) -> record.Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.kind)

      (* native kernel_exec_provider_primitives.with_brk *)
      let soma_native_6b65726e656c5f657865635f70726f76696465725f7072696d697469766573_776974685f62726b : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Uint63.t -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> Kernel_process.with_brk

      (* native kernel_exec_provider_primitives.with_env *)
      let soma_native_6b65726e656c5f657865635f70726f76696465725f7072696d697469766573_776974685f656e76 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> string list -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> Kernel_process.with_env

      (* native kernel_exec_provider_primitives.with_exe *)
      let soma_native_6b65726e656c5f657865635f70726f76696465725f7072696d697469766573_776974685f657865 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> string -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> Kernel_process.with_exe

      (* native kernel_exec_provider_primitives.with_maps *)
      let soma_native_6b65726e656c5f657865635f70726f76696465725f7072696d697469766573_776974685f6d617073 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> (Uint63.t * Uint63.t) list -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> Kernel_process.with_maps

      (* native kernel_exec_provider_primitives.cwd *)
      let soma_native_6b65726e656c5f657865635f70726f76696465725f7072696d697469766573_637764 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> string) =
        fun a0 -> Kernel_process.read_cwd

      (* native kernel_exec_provider_primitives.alive *)
      let soma_native_6b65726e656c5f657865635f70726f76696465725f7072696d697469766573_616c697665 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> bool -> unit) =
        fun a0 -> (fun (record : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) value -> record.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.alive <- value)

      (* native kernel_exec_provider_primitives.build *)
      let soma_native_6b65726e656c5f657865635f70726f76696465725f7072696d697469766573_6275696c64 : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node) Kernel_exec.SearchBindings.effects -> Soma_nat.nat -> Soma_nat.nat -> Soma_nat.nat -> Soma_nat.nat -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node -> string option) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread list) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> bool) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> bool -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread list -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Kernel_exec.exec_text -> string -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Kernel_exec.exec_texts -> string list -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Kernel_exec.exec_word -> Uint63.t -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> string -> string list -> string list -> unit) -> (Soma_handles.exception_value -> (Soma_handles.exception_value) Kernel_exec.exec_error) -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node -> Soma_nat.nat -> string Soma_handles.promise) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> unit) -> ((unit, Uint63.t Soma_handles.promise) Soma_effect.callback, Uint63.t Soma_handles.promise) Soma_effect.callback -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node -> Soma_algebraic_d3bc253d5da62afacf8ae0e9873d8741226c7f440c67c7032bb363a7ad34c1c7.image Soma_handles.promise) -> (Soma_algebraic_d3bc253d5da62afacf8ae0e9873d8741226c7f440c67c7032bb363a7ad34c1c7.image -> Kernel_exec.image_view) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> Uint63.t -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Uint63.t * Uint63.t) list -> unit) -> (Soma_algebraic_d3bc253d5da62afacf8ae0e9873d8741226c7f440c67c7032bb363a7ad34c1c7.image -> string list -> string list -> string -> (Uint63.t * (Uint63.t * Uint63.t))) -> (Uint63.t -> Uint63.t option) -> (string -> Soma_handles.exception_value) -> (Uint63.t -> string -> unit) -> (unit -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Soma_nat.nat -> Uint63.t -> unit) -> (string -> string -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node, Soma_algebraic_d3bc253d5da62afacf8ae0e9873d8741226c7f440c67c7032bb363a7ad34c1c7.image) Kernel_exec.NativeBindings.effects) =
        fun a0 -> Kernel_exec.make_effects

      (* native kernel_exec_provider_primitives.entry *)
      let soma_native_6b65726e656c5f657865635f70726f76696465725f7072696d697469766573_656e747279 : 'a 'b. (unit) -> (('a -> 'b) -> ('a, 'b) Soma_effect.callback) =
        fun a0 -> Fun.id

      (* native kernel_exec_provider_primitives.build_search *)
      let soma_native_6b65726e656c5f657865635f70726f76696465725f7072696d697469766573_6275696c645f736561726368 : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> string) -> (string -> string -> Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node option) -> Soma_callable_fc06102cdf457d32115998f5bcaa52f1c50894a606801b67c7fdd3a493c5900e.t -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node) Kernel_exec.SearchBindings.effects) =
        fun a0 -> Kernel_exec.make_search

      (* native kernel_exec_provider_primitives.image_brk *)
      let soma_native_6b65726e656c5f657865635f70726f76696465725f7072696d697469766573_696d6167655f62726b : (unit) -> (Soma_algebraic_d3bc253d5da62afacf8ae0e9873d8741226c7f440c67c7032bb363a7ad34c1c7.image -> Uint63.t) =
        fun a0 -> (fun (record : Soma_algebraic_d3bc253d5da62afacf8ae0e9873d8741226c7f440c67c7032bb363a7ad34c1c7.image) -> record.Soma_algebraic_d3bc253d5da62afacf8ae0e9873d8741226c7f440c67c7032bb363a7ad34c1c7.brk)

      (* native kernel_exec_provider_primitives.select_texts *)
      let soma_native_6b65726e656c5f657865635f70726f76696465725f7072696d697469766573_73656c6563745f7465787473 : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> string list -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> string list -> unit) -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Kernel_exec.exec_texts -> string list -> unit) =
        fun a0 -> Kernel_exec.select_texts

      (* native kernel_exec_provider_primitives.write_state *)
      let soma_native_6b65726e656c5f657865635f70726f76696465725f7072696d697469766573_77726974655f7374617465 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> unit) =
        fun a0 -> (fun (record : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) value -> record.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.process_state <- value)

      (* native kernel_exec_provider_primitives.image_entry *)
      let soma_native_6b65726e656c5f657865635f70726f76696465725f7072696d697469766573_696d6167655f656e747279 : (unit) -> (Soma_algebraic_d3bc253d5da62afacf8ae0e9873d8741226c7f440c67c7032bb363a7ad34c1c7.image -> Uint63.t) =
        fun a0 -> (fun (record : Soma_algebraic_d3bc253d5da62afacf8ae0e9873d8741226c7f440c67c7032bb363a7ad34c1c7.image) -> record.Soma_algebraic_d3bc253d5da62afacf8ae0e9873d8741226c7f440c67c7032bb363a7ad34c1c7.entry)

      (* native kernel_exec_provider_primitives.image_fixed *)
      let soma_native_6b65726e656c5f657865635f70726f76696465725f7072696d697469766573_696d6167655f6669786564 : (unit) -> (Soma_algebraic_d3bc253d5da62afacf8ae0e9873d8741226c7f440c67c7032bb363a7ad34c1c7.image -> (Uint63.t * Uint63.t * bool) list) =
        fun a0 -> (fun (record : Soma_algebraic_d3bc253d5da62afacf8ae0e9873d8741226c7f440c67c7032bb363a7ad34c1c7.image) -> record.Soma_algebraic_d3bc253d5da62afacf8ae0e9873d8741226c7f440c67c7032bb363a7ad34c1c7.fixed)

      (* native kernel_exec_provider_primitives.with_brk_hi *)
      let soma_native_6b65726e656c5f657865635f70726f76696465725f7072696d697469766573_776974685f62726b5f6869 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Uint63.t -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> Kernel_process.with_brk_hi

      (* native kernel_exec_provider_primitives.with_brk_lo *)
      let soma_native_6b65726e656c5f657865635f70726f76696465725f7072696d697469766573_776974685f62726b5f6c6f : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Uint63.t -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> Kernel_process.with_brk_lo

      (* native kernel_exec_provider_primitives.elf_error *)
      let soma_native_6b65726e656c5f657865635f70726f76696465725f7072696d697469766573_656c665f6572726f72 : (string) -> (Soma_handles.exception_value) =
        fun a0 -> Elf.Bad a0

      (* native kernel_exec_provider_primitives.select_word *)
      let soma_native_6b65726e656c5f657865635f70726f76696465725f7072696d697469766573_73656c6563745f776f7264 : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> unit) -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Kernel_exec.exec_word -> Uint63.t -> unit) =
        fun a0 -> Kernel_exec.select_word

      (* native kernel_exec_provider_primitives.fixed_ranges *)
      let soma_native_6b65726e656c5f657865635f70726f76696465725f7072696d697469766573_66697865645f72616e676573 : (unit) -> ((((Uint63.t * Uint63.t * bool) -> (Uint63.t * Uint63.t)) -> (Uint63.t * Uint63.t * bool) list -> (Uint63.t * Uint63.t) list) -> (Uint63.t * Uint63.t * bool) list -> (Uint63.t * Uint63.t) list) =
        fun a0 -> Kernel_exec.keep_segments

      (* native kernel_exec_provider_primitives.parent *)
      let soma_native_6b65726e656c5f657865635f70726f76696465725f7072696d697469766573_706172656e74 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) =
        fun a0 -> (fun (record : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) -> record.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc)

      (* native kernel_exec_provider_primitives.with_sigreturn *)
      let soma_native_6b65726e656c5f657865635f70726f76696465725f7072696d697469766573_776974685f73696772657475726e : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Uint63.t -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> Kernel_process.with_sigreturn_pc

      (* native kernel_exec_provider_primitives.threads *)
      let soma_native_6b65726e656c5f657865635f70726f76696465725f7072696d697469766573_74687265616473 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread list) =
        fun a0 -> Kernel_process.read_threads

      (* native kernel_exec_provider_primitives.classify *)
      let soma_native_6b65726e656c5f657865635f70726f76696465725f7072696d697469766573_636c617373696679 : (unit) -> ((Soma_handles.exception_value -> string option) -> (Soma_handles.exception_value -> Uint63.t option) -> Soma_handles.exception_value -> (Soma_handles.exception_value) Kernel_exec.exec_error) =
        fun a0 -> Kernel_exec.classify_failure

      (* native kernel_exec_provider_primitives.with_threads *)
      let soma_native_6b65726e656c5f657865635f70726f76696465725f7072696d697469766573_776974685f74687265616473 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread list -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> Kernel_process.with_threads

      (* native kernel_exec_elf_native.invoke_load *)
      let soma_native_6b65726e656c5f657865635f656c665f6e6174697665_696e766f6b655f6c6f6164 : ((Soma_callable_607c747f1c4579ff23eb2b46e5acb3b51d6607b826eb0c74c40aa1b53e7c8cc6.t) * ((Soma_callable_5b9a7bc6bd888955083cc45231ee407b6c8a77237c3dd88bd9fbf2cb8eb58429.t option) * ((string -> Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node option) * (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node)))) -> (Soma_algebraic_d3bc253d5da62afacf8ae0e9873d8741226c7f440c67c7032bb363a7ad34c1c7.image Soma_handles.promise) =
        fun (a0, (a1, (a2, a3))) -> a0 ?claim:a1 ~resolve:a2 a3

      (* native kernel_exec_elf_native.invoke_lookup *)
      let soma_native_6b65726e656c5f657865635f656c665f6e6174697665_696e766f6b655f6c6f6f6b7570 : ((Soma_callable_4204a9985bd8158492e8121f0e454b05efc18c387fe2ea1a597626f79216cf79.t) * ((bool option) * ((string) * (string)))) -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node option) =
        fun (a0, (a1, (a2, a3))) -> a0 ?follow:a1 ~cwd:a2 a3

      (* native kernel_exec_elf_native.borrow *)
      let soma_native_6b65726e656c5f657865635f656c665f6e6174697665_626f72726f77 : 'a 'b. (unit) -> (('a, 'b) Soma_effect.callback -> 'a -> 'b) =
        fun a0 -> Fun.id

      (* native kernel_exec_elf_native.invoke_stack *)
      let soma_native_6b65726e656c5f657865635f656c665f6e6174697665_696e766f6b655f737461636b : ((Soma_callable_911f88cee247fb7d55abd20e688a36b6ead7a9a96502f816bc13fee22df8613b.t) * ((Soma_algebraic_d3bc253d5da62afacf8ae0e9873d8741226c7f440c67c7032bb363a7ad34c1c7.image) * ((string list) * ((string list) * (string))))) -> ((Uint63.t * (Uint63.t * Uint63.t))) =
        fun (a0, (a1, (a2, (a3, a4)))) -> a0 a1 ~argv:a2 ~envp:a3 ~execfn:a4

      (* native kernel_exec_clone_root_primitives.invoke_process *)
      let soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_696e766f6b655f70726f63657373 : (unit) -> (Soma_callable_bda84d4b2d2e6019dbbde078a48eb910e8121104b8d2dcbd1330e19eee5ecea6.t -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc option -> unit -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) =
        fun a0 -> fun receiver value0 value1 -> receiver ?parent:value0 value1

      (* native kernel_exec_clone_root_primitives.pstate_value *)
      let soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_7073746174655f76616c7565 : (unit) -> (Soma_nat.nat) =
        fun a0 -> Guest.r_pstate

      (* native kernel_exec_clone_root_primitives.invoke_cow *)
      let soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_696e766f6b655f636f77 : (unit) -> (Soma_callable_41b35cf017f120d7e5ebd0922e97c0b5caecaa866e407d368577665c383d0da5.t -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> bool) =
        fun a0 -> fun receiver value0 value1 -> receiver ~parent:value0 value1

      (* native kernel_exec_clone_root_primitives.descriptor_perform *)
      let soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_64657363726970746f725f706572666f726d : (unit) -> ((Kernel_objects.Layout.fd, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, Net.flow) Kernel_descriptor.effects -> (Kernel_objects.Layout.fd, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, Net.flow, unit) Kernel_descriptor.descriptor_action -> unit) =
        fun a0 -> Descriptor_runtime.perform

      (* native kernel_exec_clone_root_primitives.fd_value *)
      let soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_66645f76616c7565 : (unit) -> (Soma_callable_f4dc48bc06f64a90b6470f7e8f89a4212a230909e38a073fcf34ba13b474cccc.t) =
        fun a0 -> fd_effects

      (* native kernel_exec_clone_root_primitives.sync_value *)
      let soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_73796e635f76616c7565 : (unit) -> (unit -> unit) =
        fun a0 -> Guest.sync_icache

      (* native kernel_exec_clone_root_primitives.launch_entry *)
      let soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_6c61756e63685f656e747279 : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Guest.ctx, unit Soma_handles.promise, (unit) Lwt.u) Kernel_clone.effects -> Soma_nat.nat -> Soma_nat.nat -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t Soma_handles.promise) =
        fun a0 -> Clone.launch

      (* native kernel_exec_clone_root_primitives.claim_value *)
      let soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_636c61696d5f76616c7565 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Soma_callable_5b9a7bc6bd888955083cc45231ee407b6c8a77237c3dd88bd9fbf2cb8eb58429.t) =
        fun a0 -> claim_fixed

      (* native kernel_exec_clone_root_primitives.logger_value *)
      let soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_6c6f676765725f76616c7565 : (unit) -> ((Soma_callable_b5a84e1d79fc47cef6d9adbb40664ab3b387eed8e1eb1d0da075e89d846b33bc.t, unit) Soma_effect.callback -> unit) =
        fun a0 -> Log.warn

      (* native kernel_exec_clone_root_primitives.release_value *)
      let soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_72656c656173655f76616c7565 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> unit) =
        fun a0 -> release_vfork

      (* native kernel_exec_clone_root_primitives.run_builtin_value *)
      let soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_72756e5f6275696c74696e5f76616c7565 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> string -> string list -> string list -> unit) =
        fun a0 -> run_builtin

      (* native kernel_exec_clone_root_primitives.head_value *)
      let soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_686561645f76616c7565 : (unit) -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node -> Soma_nat.nat -> string Soma_handles.promise) =
        fun a0 -> Elf.head

      (* native kernel_exec_clone_root_primitives.builtin_value *)
      let soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_6275696c74696e5f76616c7565 : (unit) -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node -> string option) =
        fun a0 -> builtin_of_node

      (* native kernel_exec_clone_root_primitives.invoke_allocate *)
      let soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_696e766f6b655f616c6c6f63617465 : (unit) -> (Soma_callable_8640cfbe66dcecaa07de1f00080315b3f8983589e8da873d27a5270dceca8684.t -> Uint63.t option -> Uint63.t -> Uint63.t option) =
        fun a0 -> fun receiver value0 value1 -> receiver ?align:value0 value1

      (* native kernel_exec_clone_root_primitives.stack_value *)
      let soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_737461636b5f76616c7565 : (unit) -> (Soma_callable_911f88cee247fb7d55abd20e688a36b6ead7a9a96502f816bc13fee22df8613b.t) =
        fun a0 -> Elf.setup_stack

      (* native kernel_exec_clone_root_primitives.read_context_value *)
      let soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_726561645f636f6e746578745f76616c7565 : (unit) -> (Guest.ctx -> Soma_nat.nat -> Uint63.t) =
        fun a0 -> Guest.get

      (* native kernel_exec_clone_root_primitives.cow_value *)
      let soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_636f775f76616c7565 : (unit) -> (Soma_callable_41b35cf017f120d7e5ebd0922e97c0b5caecaa866e407d368577665c383d0da5.t) =
        fun a0 -> make_cow_child

      (* native kernel_exec_clone_root_primitives.scope_value *)
      let soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_73636f70655f76616c7565 : (unit) -> (Guest.space option -> (unit, Uint63.t Soma_handles.promise) Soma_effect.callback -> Uint63.t Soma_handles.promise) =
        fun a0 -> Guest.with_space

      (* native kernel_exec_clone_root_primitives.pc_value *)
      let soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_70635f76616c7565 : (unit) -> (Soma_nat.nat) =
        fun a0 -> Guest.r_pc

      (* native kernel_exec_clone_root_primitives.invoke_fd *)
      let soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_696e766f6b655f6664 : (unit) -> (Soma_callable_f4dc48bc06f64a90b6470f7e8f89a4212a230909e38a073fcf34ba13b474cccc.t -> (Soma_nat.nat -> Uint63.t) option -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Kernel_objects.Layout.fd, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, Net.flow) Kernel_descriptor.effects) =
        fun a0 -> fun receiver value0 value1 -> receiver ?arg:value0 value1

      (* native kernel_exec_clone_root_primitives.clone_entry *)
      let soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_636c6f6e655f656e747279 : (unit) -> ((Guest.ctx -> Guest.ctx) -> (Guest.ctx -> Soma_nat.nat -> Uint63.t -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t option -> Guest.ctx -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> unit) Soma_handles.reference -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> Kernel_objects.Layout.fd -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> bool) -> (Guest.ctx -> Soma_nat.nat -> Uint63.t) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Guest.ctx, unit Soma_handles.promise, (unit) Lwt.u) Kernel_clone.effects) =
        fun a0 -> Kernel_clone_provider.make

      (* native kernel_exec_clone_root_primitives.warn_entry *)
      let soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_7761726e5f656e747279 : (unit) -> (((Soma_callable_b5a84e1d79fc47cef6d9adbb40664ab3b387eed8e1eb1d0da075e89d846b33bc.t, unit) Soma_effect.callback -> unit) -> string -> string -> unit) =
        fun a0 -> Kernel_runtime_logging.log_exec

      (* native kernel_exec_clone_root_primitives.thread_value *)
      let soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_7468726561645f76616c7565 : (unit) -> (Soma_callable_53f9c62e9ba4204c1abfcb2ad2e253638bfd4b533f9936b8167ccb0723f6a07b.t) =
        fun a0 -> new_thread

      (* native kernel_exec_clone_root_primitives.exec_entry *)
      let soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_657865635f656e747279 : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node) Kernel_exec.SearchBindings.effects -> Soma_nat.nat -> Soma_nat.nat -> Soma_nat.nat -> Soma_nat.nat -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node -> string option) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> string -> string list -> string list -> unit) -> (Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node -> Soma_nat.nat -> string Soma_handles.promise) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> unit) -> ((unit, Uint63.t Soma_handles.promise) Soma_effect.callback -> Uint63.t Soma_handles.promise) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node -> Soma_algebraic_d3bc253d5da62afacf8ae0e9873d8741226c7f440c67c7032bb363a7ad34c1c7.image Soma_handles.promise) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> Uint63.t -> unit) -> (Soma_algebraic_d3bc253d5da62afacf8ae0e9873d8741226c7f440c67c7032bb363a7ad34c1c7.image -> string list -> string list -> string -> (Uint63.t * (Uint63.t * Uint63.t))) -> (Uint63.t -> Uint63.t option) -> (Uint63.t -> string -> unit) -> (unit -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Soma_nat.nat -> Uint63.t -> unit) -> (string -> string -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node, Soma_algebraic_d3bc253d5da62afacf8ae0e9873d8741226c7f440c67c7032bb363a7ad34c1c7.image) Kernel_exec.NativeBindings.effects) =
        fun a0 -> Kernel_exec_provider.make

      (* native kernel_exec_clone_root_primitives.sp_value *)
      let soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_73705f76616c7565 : (unit) -> (Soma_nat.nat) =
        fun a0 -> Guest.r_sp

      (* native kernel_exec_clone_root_primitives.load_value *)
      let soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_6c6f61645f76616c7565 : (unit) -> (Soma_callable_607c747f1c4579ff23eb2b46e5acb3b51d6607b826eb0c74c40aa1b53e7c8cc6.t) =
        fun a0 -> Elf.load

      (* native kernel_exec_clone_root_primitives.allocate_value *)
      let soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_616c6c6f636174655f76616c7565 : (unit) -> (Soma_callable_8640cfbe66dcecaa07de1f00080315b3f8983589e8da873d27a5270dceca8684.t) =
        fun a0 -> Mem.alloc

      (* native kernel_exec_clone_root_primitives.invoke_thread *)
      let soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_696e766f6b655f746872656164 : (unit) -> (Soma_callable_53f9c62e9ba4204c1abfcb2ad2e253638bfd4b533f9936b8167ccb0723f6a07b.t -> Uint63.t option -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Guest.ctx -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) =
        fun a0 -> fun receiver value0 value1 value2 -> receiver ?tid:value0 value1 value2

      (* native kernel_exec_clone_root_primitives.descriptor_copy *)
      let soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_64657363726970746f725f636f7079 : (unit) -> (Uint63.t -> Kernel_objects.Layout.fd -> (Kernel_objects.Layout.fd, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, Net.flow, unit) Kernel_descriptor.descriptor_action) =
        fun a0 -> Descriptor.copy_entry

      (* native kernel_exec_clone_root_primitives.register_value *)
      let soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_72656769737465725f76616c7565 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Soma_nat.nat -> Uint63.t -> unit) =
        fun a0 -> set_reg

      (* native kernel_exec_clone_root_primitives.set_context_value *)
      let soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_7365745f636f6e746578745f76616c7565 : (unit) -> (Guest.ctx -> Soma_nat.nat -> Uint63.t -> unit) =
        fun a0 -> Guest.set

      (* native kernel_exec_clone_root_primitives.execute_entry *)
      let soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_657865637574655f656e747279 : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node, Soma_algebraic_d3bc253d5da62afacf8ae0e9873d8741226c7f440c67c7032bb363a7ad34c1c7.image) Kernel_exec.NativeBindings.effects -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> string -> string list -> string list -> Uint63.t Soma_handles.promise) =
        fun a0 -> Exec_runtime.execute

      (* native kernel_exec_clone_root_primitives.map_value *)
      let soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_6d61705f76616c7565 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> Uint63.t -> unit) =
        fun a0 -> add_map

      (* native kernel_exec_clone_root_primitives.tls_value *)
      let soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_746c735f76616c7565 : (unit) -> (Soma_nat.nat) =
        fun a0 -> Guest.r_tpidr

      (* native kernel_exec_clone_root_primitives.close_value *)
      let soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_636c6f73655f76616c7565 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> unit) =
        fun a0 -> close_cloexec

      (* native kernel_exec_clone_root_primitives.elf_entry *)
      let soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_656c665f656e747279 : (unit) -> (Soma_callable_607c747f1c4579ff23eb2b46e5acb3b51d6607b826eb0c74c40aa1b53e7c8cc6.t -> Soma_callable_4204a9985bd8158492e8121f0e454b05efc18c387fe2ea1a597626f79216cf79.t -> Soma_callable_911f88cee247fb7d55abd20e688a36b6ead7a9a96502f816bc13fee22df8613b.t -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Soma_callable_5b9a7bc6bd888955083cc45231ee407b6c8a77237c3dd88bd9fbf2cb8eb58429.t) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node -> Soma_algebraic_d3bc253d5da62afacf8ae0e9873d8741226c7f440c67c7032bb363a7ad34c1c7.image Soma_handles.promise) * (Soma_algebraic_d3bc253d5da62afacf8ae0e9873d8741226c7f440c67c7032bb363a7ad34c1c7.image -> string list -> string list -> string -> (Uint63.t * (Uint63.t * Uint63.t))))) =
        fun a0 -> Kernel_exec_elf.providers

      (* native kernel_exec_clone_root_primitives.process_value *)
      let soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_70726f636573735f76616c7565 : (unit) -> (Soma_callable_bda84d4b2d2e6019dbbde078a48eb910e8121104b8d2dcbd1330e19eee5ecea6.t) =
        fun a0 -> new_proc

      (* native kernel_exec_clone_root_primitives.lookup_value *)
      let soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_6c6f6f6b75705f76616c7565 : (unit) -> (Soma_callable_4204a9985bd8158492e8121f0e454b05efc18c387fe2ea1a597626f79216cf79.t) =
        fun a0 -> Vfs.lookup

      (* native kernel_exec_clone_root_primitives.copy_context_value *)
      let soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_636f70795f636f6e746578745f76616c7565 : (unit) -> (Guest.ctx -> Guest.ctx) =
        fun a0 -> Guest.ctx_copy

      (* native kernel_exec_clone_root_primitives.drop_value *)
      let soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_64726f705f76616c7565 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> unit) =
        fun a0 -> drop_space

      (* native kernel_exec_clone_root_primitives.search_value *)
      let soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_7365617263685f76616c7565 : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node) Kernel_exec.SearchBindings.effects) =
        fun a0 -> exec_search_effects

      (* native kernel_exec_clone_root_primitives.leave_value *)
      let soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_6c656176655f76616c7565 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> unit) =
        fun a0 -> leave_fixed

      (* native kernel_exec_clone_root_primitives.spawn_value *)
      let soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_737061776e5f76616c7565 : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> unit) Soma_handles.reference) =
        fun a0 -> spawn_thread_ref

      (* native kernel_exec_clone_root_primitives.poke_value *)
      let soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_706f6b655f76616c7565 : (unit) -> (Uint63.t -> string -> unit) =
        fun a0 -> Guest.poke

      (* native kernel_deferred_logging_primitives.print_denied *)
      let soma_native_6b65726e656c5f64656665727265645f6c6f6767696e675f7072696d697469766573_7072696e745f64656e696564 : ((Soma_callable_04736b36d0ccb876d48f184bf5ee7e9e5222334334b4726c5e6308583d2c39a8.t) * ((Uint63.t) * ((string) * (Uint63.t)))) -> (unit) =
        fun (a0, (a1, (a2, a3))) -> Fun.id a0 "[%d] connect to %s:%d denied by egress policy" a1 a2 a3

      (* native kernel_deferred_logging_primitives.join_arguments *)
      let soma_native_6b65726e656c5f64656665727265645f6c6f6767696e675f7072696d697469766573_6a6f696e5f617267756d656e7473 : (string list) -> (string) =
        fun a0 -> String.concat " " a0

      (* native kernel_deferred_logging_primitives.print_dns *)
      let soma_native_6b65726e656c5f64656665727265645f6c6f6767696e675f7072696d697469766573_7072696e745f646e73 : ((Soma_callable_65d439d1fdd7872f17017e1a2c79e09002d957d6db02057696762e05a9154bb2.t) * (string)) -> (unit) =
        fun (a0, a1) -> Fun.id a0 "udp send: dns query %s" a1

      (* native kernel_deferred_logging_primitives.print_program *)
      let soma_native_6b65726e656c5f64656665727265645f6c6f6767696e675f7072696d697469766573_7072696e745f70726f6772616d : ((Soma_callable_04736b36d0ccb876d48f184bf5ee7e9e5222334334b4726c5e6308583d2c39a8.t) * ((Uint63.t) * ((string) * (Uint63.t)))) -> (unit) =
        fun (a0, (a1, (a2, a3))) -> Fun.id a0 "[%d] shell runs %s as [%d]" a1 a2 a3

      (* native kernel_deferred_logging_primitives.buffer_text *)
      let soma_native_6b65726e656c5f64656665727265645f6c6f6767696e675f7072696d697469766573_6275666665725f74657874 : (Soma_effect.text_buffer) -> (string) =
        fun a0 -> Buffer.contents a0

      (* native kernel_deferred_logging_primitives.print_exec *)
      let soma_native_6b65726e656c5f64656665727265645f6c6f6767696e675f7072696d697469766573_7072696e745f65786563 : ((Soma_callable_b5a84e1d79fc47cef6d9adbb40664ab3b387eed8e1eb1d0da075e89d846b33bc.t) * ((string) * (string))) -> (unit) =
        fun (a0, (a1, a2)) -> Fun.id a0 "execve %s: %s" a1 a2

      (* native kernel_deferred_logging_primitives.print_path *)
      let soma_native_6b65726e656c5f64656665727265645f6c6f6767696e675f7072696d697469766573_7072696e745f70617468 : ((Soma_callable_b312915894b56aaa8ba4bc1728e1c55324f2e57bf67ca02f5fedd7e71ae5f65f.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * (string))))) -> (unit) =
        fun (a0, (a1, (a2, (a3, a4)))) -> Fun.id a0 "[%d/%d] sys %d path %S" a1 a2 a3 a4

      (* native kernel_deferred_logging_primitives.print_connect_error *)
      let soma_native_6b65726e656c5f64656665727265645f6c6f6767696e675f7072696d697469766573_7072696e745f636f6e6e6563745f6572726f72 : ((Soma_callable_50306874669c378f807358942744d73e5092ececeb91241b74157f8a67a4e5f2.t) * ((Uint63.t) * ((string) * ((Uint63.t) * (string))))) -> (unit) =
        fun (a0, (a1, (a2, (a3, a4)))) -> Fun.id a0 "[%d] connect %s:%d failed: %s" a1 a2 a3 a4

      (* native kernel_deferred_logging_primitives.print_unknown *)
      let soma_native_6b65726e656c5f64656665727265645f6c6f6767696e675f7072696d697469766573_7072696e745f756e6b6e6f776e : ((Soma_callable_715631601db1a17a3ceb3bed7170ec8cd27d7978e6023baf1dd0d5e79e319761.t) * ((Uint63.t) * (Uint63.t))) -> (unit) =
        fun (a0, (a1, a2)) -> Fun.id a0 "[%d] unimplemented syscall %d" a1 a2

      (* native kernel_deferred_logging_primitives.print_builtin *)
      let soma_native_6b65726e656c5f64656665727265645f6c6f6767696e675f7072696d697469766573_7072696e745f6275696c74696e : ((Soma_callable_04736b36d0ccb876d48f184bf5ee7e9e5222334334b4726c5e6308583d2c39a8.t) * ((Uint63.t) * ((string) * (Uint63.t)))) -> (unit) =
        fun (a0, (a1, (a2, a3))) -> Fun.id a0 "[%d] builtin %s exited %d" a1 a2 a3

      (* native kernel_deferred_logging_primitives.print_connect *)
      let soma_native_6b65726e656c5f64656665727265645f6c6f6767696e675f7072696d697469766573_7072696e745f636f6e6e656374 : ((Soma_callable_04736b36d0ccb876d48f184bf5ee7e9e5222334334b4726c5e6308583d2c39a8.t) * ((Uint63.t) * ((string) * (Uint63.t)))) -> (unit) =
        fun (a0, (a1, (a2, a3))) -> Fun.id a0 "[%d] connect %s:%d" a1 a2 a3

      (* native kernel_clone_provider_primitives.with_break *)
      let soma_native_6b65726e656c5f636c6f6e655f70726f76696465725f7072696d697469766573_776974685f627265616b : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Uint63.t -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> Kernel_process.with_brk

      (* native kernel_clone_provider_primitives.with_umask *)
      let soma_native_6b65726e656c5f636c6f6e655f70726f76696465725f7072696d697469766573_776974685f756d61736b : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Uint63.t -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> Kernel_process.with_umask

      (* native kernel_clone_provider_primitives.with_break_low *)
      let soma_native_6b65726e656c5f636c6f6e655f70726f76696465725f7072696d697469766573_776974685f627265616b5f6c6f77 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Uint63.t -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> Kernel_process.with_brk_lo

      (* native kernel_clone_provider_primitives.descriptors *)
      let soma_native_6b65726e656c5f636c6f6e655f70726f76696465725f7072696d697469766573_64657363726970746f7273 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> (Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table) =
        fun a0 -> Kernel_process.read_fds

      (* native kernel_clone_provider_primitives.thread_owner *)
      let soma_native_6b65726e656c5f636c6f6e655f70726f76696465725f7072696d697469766573_7468726561645f6f776e6572 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) =
        fun a0 -> (fun (record : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) -> record.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc)

      (* native kernel_clone_provider_primitives.with_env *)
      let soma_native_6b65726e656c5f636c6f6e655f70726f76696465725f7072696d697469766573_776974685f656e76 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> string list -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> Kernel_process.with_env

      (* native kernel_clone_provider_primitives.with_exe *)
      let soma_native_6b65726e656c5f636c6f6e655f70726f76696465725f7072696d697469766573_776974685f657865 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> string -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> Kernel_process.with_exe

      (* native kernel_clone_provider_primitives.process_window *)
      let soma_native_6b65726e656c5f636c6f6e655f70726f76696465725f7072696d697469766573_70726f636573735f77696e646f77 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Guest.space option) =
        fun a0 -> Kernel_process.read_guest_window

      (* native kernel_clone_provider_primitives.exe *)
      let soma_native_6b65726e656c5f636c6f6e655f70726f76696465725f7072696d697469766573_657865 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> string) =
        fun a0 -> Kernel_process.read_exe

      (* native kernel_clone_provider_primitives.low *)
      let soma_native_6b65726e656c5f636c6f6e655f70726f76696465725f7072696d697469766573_6c6f77 : (unit) -> (Soma_algebraic_84d1dd4ba5ee8292b9a8835aa4dfe72edf958d496ee4f9224f69761a980ff162.space -> Uint63.t) =
        fun a0 -> (fun (record : Soma_algebraic_84d1dd4ba5ee8292b9a8835aa4dfe72edf958d496ee4f9224f69761a980ff162.space) -> record.Soma_algebraic_84d1dd4ba5ee8292b9a8835aa4dfe72edf958d496ee4f9224f69761a980ff162.lo)

      (* native kernel_clone_provider_primitives.pid *)
      let soma_native_6b65726e656c5f636c6f6e655f70726f76696465725f7072696d697469766573_706964 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Uint63.t) =
        fun a0 -> Kernel_process.read_pid

      (* native kernel_clone_provider_primitives.high *)
      let soma_native_6b65726e656c5f636c6f6e655f70726f76696465725f7072696d697469766573_68696768 : (unit) -> (Soma_algebraic_84d1dd4ba5ee8292b9a8835aa4dfe72edf958d496ee4f9224f69761a980ff162.space -> Uint63.t) =
        fun a0 -> (fun (record : Soma_algebraic_84d1dd4ba5ee8292b9a8835aa4dfe72edf958d496ee4f9224f69761a980ff162.space) -> record.Soma_algebraic_84d1dd4ba5ee8292b9a8835aa4dfe72edf958d496ee4f9224f69761a980ff162.hi)

      (* native kernel_clone_provider_primitives.mask *)
      let soma_native_6b65726e656c5f636c6f6e655f70726f76696465725f7072696d697469766573_6d61736b : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Uint63.t) =
        fun a0 -> (fun (record : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) -> record.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.sigmask)

      (* native kernel_clone_provider_primitives.peek *)
      let soma_native_6b65726e656c5f636c6f6e655f70726f76696465725f7072696d697469766573_7065656b : (unit) -> (Uint63.t -> Uint63.t -> string) =
        fun a0 -> Guest.peek

      (* native kernel_clone_provider_primitives.poke *)
      let soma_native_6b65726e656c5f636c6f6e655f70726f76696465725f7072696d697469766573_706f6b65 : (unit) -> (Uint63.t -> string -> unit) =
        fun a0 -> Guest.poke

      (* native kernel_clone_provider_primitives.wait *)
      let soma_native_6b65726e656c5f636c6f6e655f70726f76696465725f7072696d697469766573_77616974 : (unit) -> (unit -> (unit Soma_handles.promise * (unit) Lwt.u)) =
        fun a0 -> Lwt.wait

      (* native kernel_clone_provider_primitives.build *)
      let soma_native_6b65726e656c5f636c6f6e655f70726f76696465725f7072696d697469766573_6275696c64 : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Guest.ctx) -> (Guest.ctx -> Soma_nat.nat -> Uint63.t -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t option -> Guest.ctx -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Uint63.t) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t) -> (Uint63.t -> Uint63.t -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Uint63.t -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Kernel_clone.inherited_field -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Kernel_clone.cow_view) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> bool) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Soma_nat.nat -> Uint63.t) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Uint63.t * Uint63.t) list) -> (Uint63.t -> Uint63.t -> string) -> (unit -> (unit Soma_handles.promise * (unit) Lwt.u)) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (unit) Lwt.u -> unit) -> (unit Soma_handles.promise -> unit Soma_handles.promise) -> (Uint63.t -> string -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Guest.ctx, unit Soma_handles.promise, (unit) Lwt.u) Kernel_clone.effects) =
        fun a0 -> Kernel_clone.build_effects

      (* native kernel_clone_provider_primitives.range *)
      let soma_native_6b65726e656c5f636c6f6e655f70726f76696465725f7072696d697469766573_72616e6765 : (unit) -> (((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state -> (Uint63.t * Uint63.t)) =
        fun a0 -> Kernel_memory.cow_range

      (* native kernel_clone_provider_primitives.stack *)
      let soma_native_6b65726e656c5f636c6f6e655f70726f76696465725f7072696d697469766573_737461636b : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> (Uint63.t * Uint63.t * Uint63.t)) =
        fun a0 -> (fun (record : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) -> record.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.altstack)

      (* native kernel_clone_provider_primitives.umask *)
      let soma_native_6b65726e656c5f636c6f6e655f70726f76696465725f7072696d697469766573_756d61736b : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Uint63.t) =
        fun a0 -> Kernel_process.read_umask

      (* native kernel_clone_provider_primitives.environment *)
      let soma_native_6b65726e656c5f636c6f6e655f70726f76696465725f7072696d697469766573_656e7669726f6e6d656e74 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> string list) =
        fun a0 -> Kernel_process.read_env

      (* native kernel_clone_provider_primitives.put_clear_tid *)
      let soma_native_6b65726e656c5f636c6f6e655f70726f76696465725f7072696d697469766573_7075745f636c6561725f746964 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Uint63.t -> unit) =
        fun a0 -> (fun (record : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) value -> record.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.clear_tid <- value)

      (* native kernel_clone_provider_primitives.with_waiter *)
      let soma_native_6b65726e656c5f636c6f6e655f70726f76696465725f7072696d697469766573_776974685f776169746572 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> (unit) Lwt.u option -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> Kernel_process.with_vfork_waiter

      (* native kernel_clone_provider_primitives.high_read *)
      let soma_native_6b65726e656c5f636c6f6e655f70726f76696465725f7072696d697469766573_686967685f72656164 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm -> ((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state) =
        fun a0 -> (fun (record : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm) -> record.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.high_state)

      (* native kernel_clone_provider_primitives.identifier *)
      let soma_native_6b65726e656c5f636c6f6e655f70726f76696465725f7072696d697469766573_6964656e746966696572 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Uint63.t) =
        fun a0 -> (fun (record : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) -> record.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.tid)

      (* native kernel_clone_provider_primitives.put_stack *)
      let soma_native_6b65726e656c5f636c6f6e655f70726f76696465725f7072696d697469766573_7075745f737461636b : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> (Uint63.t * Uint63.t * Uint63.t) -> unit) =
        fun a0 -> (fun (record : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) value -> record.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.altstack <- value)

      (* native kernel_clone_provider_primitives.with_break_high *)
      let soma_native_6b65726e656c5f636c6f6e655f70726f76696465725f7072696d697469766573_776974685f627265616b5f68696768 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Uint63.t -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> Kernel_process.with_brk_hi

      (* native kernel_clone_provider_primitives.window *)
      let soma_native_6b65726e656c5f636c6f6e655f70726f76696465725f7072696d697469766573_77696e646f77 : (unit) -> (Guest.space -> Soma_algebraic_84d1dd4ba5ee8292b9a8835aa4dfe72edf958d496ee4f9224f69761a980ff162.space) =
        fun a0 -> Fun.id

      (* native kernel_clone_provider_primitives.break_high *)
      let soma_native_6b65726e656c5f636c6f6e655f70726f76696465725f7072696d697469766573_627265616b5f68696768 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Uint63.t) =
        fun a0 -> Kernel_process.read_brk_hi

      (* native kernel_clone_provider_primitives.parent_pages *)
      let soma_native_6b65726e656c5f636c6f6e655f70726f76696465725f7072696d697469766573_706172656e745f7061676573 : (unit) -> (((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state -> (Uint63.t, Uint63.t) Soma_effect.table option) =
        fun a0 -> Kernel_memory.parent_pages

      (* native kernel_clone_provider_primitives.current_cow *)
      let soma_native_6b65726e656c5f636c6f6e655f70726f76696465725f7072696d697469766573_63757272656e745f636f77 : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm option) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Guest.space option) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm -> ((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state) -> (((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state -> (Uint63.t * Uint63.t)) -> (((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state -> bool) -> (Guest.space -> Uint63.t) -> (Guest.space -> Uint63.t) -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Kernel_clone.cow_view) =
        fun a0 -> Kernel_clone.current_cow

      (* native kernel_clone_provider_primitives.state_read *)
      let soma_native_6b65726e656c5f636c6f6e655f70726f76696465725f7072696d697469766573_73746174655f72656164 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> (fun (record : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) -> record.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.process_state)

      (* native kernel_clone_provider_primitives.write32 *)
      let soma_native_6b65726e656c5f636c6f6e655f70726f76696465725f7072696d697469766573_77726974653332 : (unit) -> (Uint63.t -> Uint63.t -> unit) =
        fun a0 -> Guest.set_u32

      (* native kernel_clone_provider_primitives.walk_fds *)
      let soma_native_6b65726e656c5f636c6f6e655f70726f76696465725f7072696d697469766573_77616c6b5f666473 : (unit) -> ((Uint63.t -> Kernel_objects.Layout.fd -> unit) -> (Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table -> unit) =
        fun a0 -> Hashtbl.iter

      (* native kernel_clone_provider_primitives.inherit_state *)
      let soma_native_6b65726e656c5f636c6f6e655f70726f76696465725f7072696d697469766573_696e68657269745f7374617465 : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> string) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> string list) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> string list) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Uint63.t) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Uint63.t) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Uint63.t) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Uint63.t) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> string -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> string list -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> string list -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Uint63.t -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Uint63.t -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Uint63.t -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Uint63.t -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Kernel_clone.inherited_field -> unit) =
        fun a0 -> Kernel_clone.inherit_state

      (* native kernel_clone_provider_primitives.state_write *)
      let soma_native_6b65726e656c5f636c6f6e655f70726f76696465725f7072696d697469766573_73746174655f7772697465 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> unit) =
        fun a0 -> (fun (record : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) value -> record.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.process_state <- value)

      (* native kernel_clone_provider_primitives.cmdline *)
      let soma_native_6b65726e656c5f636c6f6e655f70726f76696465725f7072696d697469766573_636d646c696e65 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> string list) =
        fun a0 -> Kernel_process.read_cmdline

      (* native kernel_clone_provider_primitives.context *)
      let soma_native_6b65726e656c5f636c6f6e655f70726f76696465725f7072696d697469766573_636f6e74657874 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Guest.ctx) =
        fun a0 -> (fun (record : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) -> record.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.ctx)

      (* native kernel_clone_provider_primitives.put_mask *)
      let soma_native_6b65726e656c5f636c6f6e655f70726f76696465725f7072696d697469766573_7075745f6d61736b : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Uint63.t -> unit) =
        fun a0 -> (fun (record : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) value -> record.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.sigmask <- value)

      (* native kernel_clone_provider_primitives.process_high *)
      let soma_native_6b65726e656c5f636c6f6e655f70726f76696465725f7072696d697469766573_70726f636573735f68696768 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm option) =
        fun a0 -> Kernel_process.read_high_memory

      (* native kernel_clone_provider_primitives.process_maps *)
      let soma_native_6b65726e656c5f636c6f6e655f70726f76696465725f7072696d697469766573_70726f636573735f6d617073 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> (Uint63.t * Uint63.t) list) =
        fun a0 -> Kernel_process.read_maps

      (* native kernel_clone_provider_primitives.process_root *)
      let soma_native_6b65726e656c5f636c6f6e655f70726f76696465725f7072696d697469766573_70726f636573735f726f6f74 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Uint63.t) =
        fun a0 -> Kernel_process.read_space

      (* native kernel_clone_provider_primitives.break_low *)
      let soma_native_6b65726e656c5f636c6f6e655f70726f76696465725f7072696d697469766573_627265616b5f6c6f77 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Uint63.t) =
        fun a0 -> Kernel_process.read_brk_lo

      (* native kernel_clone_provider_primitives.break_now *)
      let soma_native_6b65726e656c5f636c6f6e655f70726f76696465725f7072696d697469766573_627265616b5f6e6f77 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Uint63.t) =
        fun a0 -> Kernel_process.read_brk

      (* native kernel_clone_provider_primitives.force_spawn *)
      let soma_native_6b65726e656c5f636c6f6e655f70726f76696465725f7072696d697469766573_666f7263655f737061776e : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> unit) Soma_handles.reference -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> unit) =
        fun a0 -> Stdlib.( ! )

      (* native kernel_clone_provider_primitives.with_cmdline *)
      let soma_native_6b65726e656c5f636c6f6e655f70726f76696465725f7072696d697469766573_776974685f636d646c696e65 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> string list -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> Kernel_process.with_cmdline

      (* native elf_layout_native.raw_u16 *)
      let soma_native_656c665f6c61796f75745f6e6174697665_7261775f753136 : (unit) -> (string -> Uint63.t -> Uint63.t) =
        fun a0 -> String.get_uint16_le

      (* native elf_layout_native.raw_u32 *)
      let soma_native_656c665f6c61796f75745f6e6174697665_7261775f753332 : (unit) -> (string -> Uint63.t -> Int32.t) =
        fun a0 -> String.get_int32_le

      (* native elf_layout_native.raw_u64 *)
      let soma_native_656c665f6c61796f75745f6e6174697665_7261775f753634 : (unit) -> (string -> Uint63.t -> Int64.t) =
        fun a0 -> String.get_int64_le

      (* native elf_layout_native.make_image *)
      let soma_native_656c665f6c61796f75745f6e6174697665_6d616b655f696d616765 : (unit) -> (Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> (Uint63.t * Uint63.t) list -> (Uint63.t * Uint63.t * bool) list -> Soma_algebraic_d3bc253d5da62afacf8ae0e9873d8741226c7f440c67c7032bb363a7ad34c1c7.image) =
        fun a0 -> (fun p0 p1 p2 p3 p4 p5 p6 p7 -> ({ Soma_algebraic_d3bc253d5da62afacf8ae0e9873d8741226c7f440c67c7032bb363a7ad34c1c7.entry = p0; Soma_algebraic_d3bc253d5da62afacf8ae0e9873d8741226c7f440c67c7032bb363a7ad34c1c7.prog_entry = p1; Soma_algebraic_d3bc253d5da62afacf8ae0e9873d8741226c7f440c67c7032bb363a7ad34c1c7.phdr = p2; Soma_algebraic_d3bc253d5da62afacf8ae0e9873d8741226c7f440c67c7032bb363a7ad34c1c7.phnum = p3; Soma_algebraic_d3bc253d5da62afacf8ae0e9873d8741226c7f440c67c7032bb363a7ad34c1c7.interp_base = p4; Soma_algebraic_d3bc253d5da62afacf8ae0e9873d8741226c7f440c67c7032bb363a7ad34c1c7.brk = p5; Soma_algebraic_d3bc253d5da62afacf8ae0e9873d8741226c7f440c67c7032bb363a7ad34c1c7.maps = p6; Soma_algebraic_d3bc253d5da62afacf8ae0e9873d8741226c7f440c67c7032bb363a7ad34c1c7.fixed = p7 } : Soma_algebraic_d3bc253d5da62afacf8ae0e9873d8741226c7f440c67c7032bb363a7ad34c1c7.image))

      (* native elf_layout_native.widen32 *)
      let soma_native_656c665f6c61796f75745f6e6174697665_776964656e3332 : (unit) -> (Int32.t -> Uint63.t) =
        fun a0 -> Int32.to_int

      (* native elf_layout_native.widen64 *)
      let soma_native_656c665f6c61796f75745f6e6174697665_776964656e3634 : (unit) -> (Int64.t -> Uint63.t) =
        fun a0 -> Int64.to_int

      (* native elf_layout_native.project_loaded *)
      let soma_native_656c665f6c61796f75745f6e6174697665_70726f6a6563745f6c6f61646564 : (unit) -> ((Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> (Uint63.t * Uint63.t) list -> (Uint63.t * Uint63.t * bool) list -> Soma_algebraic_d3bc253d5da62afacf8ae0e9873d8741226c7f440c67c7032bb363a7ad34c1c7.image) -> ((Uint63.t * Uint63.t * bool)) Elf_load.image -> Soma_algebraic_d3bc253d5da62afacf8ae0e9873d8741226c7f440c67c7032bb363a7ad34c1c7.image) =
        fun a0 -> Elf_load.public_shape

      (* native guest_layout_native.get_space *)
      let soma_native_67756573745f6c61796f75745f6e6174697665_6765745f7370616365 : (unit) -> ((Soma_algebraic_84d1dd4ba5ee8292b9a8835aa4dfe72edf958d496ee4f9224f69761a980ff162.space) Lwt.key -> Soma_algebraic_84d1dd4ba5ee8292b9a8835aa4dfe72edf958d496ee4f9224f69761a980ff162.space option) =
        fun a0 -> Lwt.get

      (* native guest_layout_native.new_space_key *)
      let soma_native_67756573745f6c61796f75745f6e6174697665_6e65775f73706163655f6b6579 : (unit) -> ((Soma_algebraic_84d1dd4ba5ee8292b9a8835aa4dfe72edf958d496ee4f9224f69761a980ff162.space) Lwt.key) =
        fun a0 -> Lwt.new_key a0

      (* native guest_layout_native.fault_value *)
      let soma_native_67756573745f6c61796f75745f6e6174697665_6661756c745f76616c7565 : (unit) -> (Soma_handles.exception_value) =
        fun a0 -> Soma_algebraic_84d1dd4ba5ee8292b9a8835aa4dfe72edf958d496ee4f9224f69761a980ff162.Fault

      (* native guest_layout_native.register_fault *)
      let soma_native_67756573745f6c61796f75745f6e6174697665_72656769737465725f6661756c74 : ((string) * (Soma_handles.exception_value)) -> (unit) =
        fun (a0, a1) -> Callback.register_exception a0 a1

      (* native guest_layout_native.use_space *)
      let soma_native_67756573745f6c61796f75745f6e6174697665_7573655f7370616365 : 'r. (unit) -> ((Soma_algebraic_84d1dd4ba5ee8292b9a8835aa4dfe72edf958d496ee4f9224f69761a980ff162.space) Lwt.key -> Soma_algebraic_84d1dd4ba5ee8292b9a8835aa4dfe72edf958d496ee4f9224f69761a980ff162.space option -> (unit -> 'r) -> 'r) =
        fun a0 -> Lwt.with_value

      (* native exec_callables.normalize *)
      let soma_native_657865635f63616c6c61626c6573_6e6f726d616c697a65 : ((Soma_callable_fc06102cdf457d32115998f5bcaa52f1c50894a606801b67c7fdd3a493c5900e.t) * ((string) * (string))) -> (string) =
        fun (a0, (a1, a2)) -> a0 ~cwd:a1 a2

    end
    (* Generated from soma/kernel_exec_clone_root.soma and its checked .exp; do not edit. *)

    type __ = Obj.t


    let __soma_brand_unit0 = object end


    let __soma_brand_bool = object end


    let __soma_brand_nat = object end


    let __soma_brand_option = object end


    let __soma_brand_prod = object end


    let __soma_brand_list = object end


    let __soma_brand_promise = object end


    let __soma_brand_deferred = object end


    let __soma_brand_reference = object end


    let __soma_brand_exception_value = object end


    let __soma_brand_ascii = object end


    let __soma_brand_string = object end


    let __soma_brand_callback = object end


    let __soma_brand_vector = object end


    let __soma_brand_text_buffer = object end


    let __soma_brand_table = object end


    let __soma_brand_progress = object end


    let __soma_brand_program = object end
    let __soma_brand_entry = object end

    type guest_space = Guest.space

    type guest_context = Guest.ctx

    type descriptor = Kernel_objects.Layout.fd

    type 't wakeup = 't Lwt.u

    type proc =
      Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc

    type thread =
      Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread

    type flow = Net.flow

    type pipe =
      Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe

    type obj =
      Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj

    type sock =
      Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock

    type node =
      Soma_algebraic_2f7dc9cf15797a676a148b1feeb30ff70f86aadcea366c733946e830b2581146.node

    type image =
      Soma_algebraic_d3bc253d5da62afacf8ae0e9873d8741226c7f440c67c7032bb363a7ad34c1c7.image

    type claim =
      Soma_callable_5b9a7bc6bd888955083cc45231ee407b6c8a77237c3dd88bd9fbf2cb8eb58429.t

    type load =
      Soma_callable_607c747f1c4579ff23eb2b46e5acb3b51d6607b826eb0c74c40aa1b53e7c8cc6.t

    type setup_stack =
      Soma_callable_911f88cee247fb7d55abd20e688a36b6ead7a9a96502f816bc13fee22df8613b.t

    type lookup =
      Soma_callable_4204a9985bd8158492e8121f0e454b05efc18c387fe2ea1a597626f79216cf79.t

    type process_factory =
      Soma_callable_bda84d4b2d2e6019dbbde078a48eb910e8121104b8d2dcbd1330e19eee5ecea6.t

    type thread_factory =
      Soma_callable_53f9c62e9ba4204c1abfcb2ad2e253638bfd4b533f9936b8167ccb0723f6a07b.t

    type ('p, 'n) search = ('p, 'n) Kernel_exec.SearchBindings.effects

    type ('p, 't, 'n, 'i) effects =
      ('p, 't, 'n, 'i) Kernel_exec.NativeBindings.effects

    type ('p, 't, 'c, 'q, 'w) effects0 = ('p, 't, 'c, 'q, 'w) Kernel_clone.effects

    type exec_format =
      Soma_callable_b5a84e1d79fc47cef6d9adbb40664ab3b387eed8e1eb1d0da075e89d846b33bc.t

    type exec_signature =
      (proc, node) search -> int -> int -> int -> int -> (node -> string option)
      -> (proc -> unit) -> (proc -> unit) -> (proc -> string -> string list ->
      string list -> unit) -> (node -> int -> string Soma_handles.promise) ->
      (proc -> unit) -> (proc -> unit) -> ((unit, Uint63.t Soma_handles.promise)
      Soma_effect.callback -> Uint63.t Soma_handles.promise) -> (proc -> node ->
      image Soma_handles.promise) -> (proc -> Uint63.t -> Uint63.t -> unit) ->
      (image -> string list -> string list -> string ->
      Uint63.t * (Uint63.t * Uint63.t)) -> (Uint63.t -> Uint63.t option) ->
      (Uint63.t -> string -> unit) -> (unit -> unit) -> (thread -> int ->
      Uint63.t -> unit) -> (string -> string -> unit) -> (proc, thread, node,
      image) effects

    (** val exec_entry : (unit, exec_signature) Soma_effect.callback **)

    let exec_entry = Kernel_exec_clone_root_bindings.soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_657865635f656e747279

    type elf_signature =
      load -> lookup -> setup_stack -> (proc -> claim) -> (proc -> node -> image
      Soma_handles.promise) * (image -> string list -> string list -> string ->
      Uint63.t * (Uint63.t * Uint63.t))

    (** val elf_entry : (unit, elf_signature) Soma_effect.callback **)

    let elf_entry = Kernel_exec_clone_root_bindings.soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_656c665f656e747279

    type clone_signature =
      (guest_context -> guest_context) -> (guest_context -> int -> Uint63.t ->
      unit) -> (proc -> Uint63.t option -> guest_context -> thread) -> (thread ->
      unit) Soma_handles.reference -> (proc -> proc) -> (proc -> Uint63.t ->
      descriptor -> unit) -> (proc -> proc -> bool) -> (guest_context -> int ->
      Uint63.t) -> (proc, thread, guest_context, unit Soma_handles.promise, unit
      wakeup) effects0

    (** val clone_entry : (unit, clone_signature) Soma_effect.callback **)

    let clone_entry = Kernel_exec_clone_root_bindings.soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_636c6f6e655f656e747279

    type warn_signature =
      ((exec_format, unit) Soma_effect.callback -> unit) -> string -> string ->
      unit

    (** val warn_entry : (unit, warn_signature) Soma_effect.callback **)

    let warn_entry = Kernel_exec_clone_root_bindings.soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_7761726e5f656e747279

    type search_type = (proc, node) search

    (** val search_value : (unit, search_type) Soma_effect.callback **)

    let search_value = Kernel_exec_clone_root_bindings.soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_7365617263685f76616c7565

    type sp_type = int

    (** val sp_value : (unit, sp_type) Soma_effect.callback **)

    let sp_value = Kernel_exec_clone_root_bindings.soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_73705f76616c7565

    type pc_type = int

    (** val pc_value : (unit, pc_type) Soma_effect.callback **)

    let pc_value = Kernel_exec_clone_root_bindings.soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_70635f76616c7565

    type pstate_type = int

    (** val pstate_value : (unit, pstate_type) Soma_effect.callback **)

    let pstate_value = Kernel_exec_clone_root_bindings.soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_7073746174655f76616c7565

    type tls_type = int

    (** val tls_value : (unit, tls_type) Soma_effect.callback **)

    let tls_value = Kernel_exec_clone_root_bindings.soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_746c735f76616c7565

    type builtin_type = node -> string option

    (** val builtin_value : (unit, builtin_type) Soma_effect.callback **)

    let builtin_value = Kernel_exec_clone_root_bindings.soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_6275696c74696e5f76616c7565

    type close_type = proc -> unit

    (** val close_value : (unit, close_type) Soma_effect.callback **)

    let close_value = Kernel_exec_clone_root_bindings.soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_636c6f73655f76616c7565

    type release_type = proc -> unit

    (** val release_value : (unit, release_type) Soma_effect.callback **)

    let release_value = Kernel_exec_clone_root_bindings.soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_72656c656173655f76616c7565

    type run_builtin_type = proc -> string -> string list -> string list -> unit

    (** val run_builtin_value : (unit, run_builtin_type) Soma_effect.callback **)

    let run_builtin_value = Kernel_exec_clone_root_bindings.soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_72756e5f6275696c74696e5f76616c7565

    type head_type = node -> int -> string Soma_handles.promise

    (** val head_value : (unit, head_type) Soma_effect.callback **)

    let head_value = Kernel_exec_clone_root_bindings.soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_686561645f76616c7565

    type leave_type = proc -> unit

    (** val leave_value : (unit, leave_type) Soma_effect.callback **)

    let leave_value = Kernel_exec_clone_root_bindings.soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_6c656176655f76616c7565

    type drop_type = proc -> unit

    (** val drop_value : (unit, drop_type) Soma_effect.callback **)

    let drop_value = Kernel_exec_clone_root_bindings.soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_64726f705f76616c7565

    type map_type = proc -> Uint63.t -> Uint63.t -> unit

    (** val map_value : (unit, map_type) Soma_effect.callback **)

    let map_value = Kernel_exec_clone_root_bindings.soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_6d61705f76616c7565

    type allocator =
      Soma_callable_8640cfbe66dcecaa07de1f00080315b3f8983589e8da873d27a5270dceca8684.t

    (** val allocate_value : (unit, allocator) Soma_effect.callback **)

    let allocate_value = Kernel_exec_clone_root_bindings.soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_616c6c6f636174655f76616c7565

    (** val invoke_allocate :
        (unit, allocator -> Uint63.t option -> Uint63.t -> Uint63.t option)
        Soma_effect.callback **)

    let invoke_allocate = Kernel_exec_clone_root_bindings.soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_696e766f6b655f616c6c6f63617465

    type poke_type = Uint63.t -> string -> unit

    (** val poke_value : (unit, poke_type) Soma_effect.callback **)

    let poke_value = Kernel_exec_clone_root_bindings.soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_706f6b655f76616c7565

    type sync_type = unit -> unit

    (** val sync_value : (unit, sync_type) Soma_effect.callback **)

    let sync_value = Kernel_exec_clone_root_bindings.soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_73796e635f76616c7565

    type register_type = thread -> int -> Uint63.t -> unit

    (** val register_value : (unit, register_type) Soma_effect.callback **)

    let register_value = Kernel_exec_clone_root_bindings.soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_72656769737465725f76616c7565

    type logger_type = (exec_format, unit) Soma_effect.callback -> unit

    (** val logger_value : (unit, logger_type) Soma_effect.callback **)

    let logger_value = Kernel_exec_clone_root_bindings.soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_6c6f676765725f76616c7565

    type load_type = load

    (** val load_value : (unit, load_type) Soma_effect.callback **)

    let load_value = Kernel_exec_clone_root_bindings.soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_6c6f61645f76616c7565

    type lookup_type = lookup

    (** val lookup_value : (unit, lookup_type) Soma_effect.callback **)

    let lookup_value = Kernel_exec_clone_root_bindings.soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_6c6f6f6b75705f76616c7565

    type stack_type = setup_stack

    (** val stack_value : (unit, stack_type) Soma_effect.callback **)

    let stack_value = Kernel_exec_clone_root_bindings.soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_737461636b5f76616c7565

    type claim_type = proc -> claim

    (** val claim_value : (unit, claim_type) Soma_effect.callback **)

    let claim_value = Kernel_exec_clone_root_bindings.soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_636c61696d5f76616c7565

    type copy_context_type = guest_context -> guest_context

    (** val copy_context_value :
        (unit, copy_context_type) Soma_effect.callback **)

    let copy_context_value = Kernel_exec_clone_root_bindings.soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_636f70795f636f6e746578745f76616c7565

    type set_context_type = guest_context -> int -> Uint63.t -> unit

    (** val set_context_value : (unit, set_context_type) Soma_effect.callback **)

    let set_context_value = Kernel_exec_clone_root_bindings.soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_7365745f636f6e746578745f76616c7565

    type spawn_type = (thread -> unit) Soma_handles.reference

    (** val spawn_value : (unit, spawn_type) Soma_effect.callback **)

    let spawn_value = Kernel_exec_clone_root_bindings.soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_737061776e5f76616c7565

    type read_context_type = guest_context -> int -> Uint63.t

    (** val read_context_value :
        (unit, read_context_type) Soma_effect.callback **)

    let read_context_value = Kernel_exec_clone_root_bindings.soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_726561645f636f6e746578745f76616c7565

    (** val scope_value :
        (unit, guest_space option -> (unit, Uint63.t Soma_handles.promise)
        Soma_effect.callback -> Uint63.t Soma_handles.promise)
        Soma_effect.callback **)

    let scope_value = Kernel_exec_clone_root_bindings.soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_73636f70655f76616c7565

    (** val thread_value : (unit, thread_factory) Soma_effect.callback **)

    let thread_value = Kernel_exec_clone_root_bindings.soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_7468726561645f76616c7565

    (** val process_value : (unit, process_factory) Soma_effect.callback **)

    let process_value = Kernel_exec_clone_root_bindings.soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_70726f636573735f76616c7565

    (** val invoke_thread :
        (unit, thread_factory -> Uint63.t option -> proc -> guest_context ->
        thread) Soma_effect.callback **)

    let invoke_thread = Kernel_exec_clone_root_bindings.soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_696e766f6b655f746872656164

    (** val invoke_process :
        (unit, process_factory -> proc option -> unit -> proc)
        Soma_effect.callback **)

    let invoke_process = Kernel_exec_clone_root_bindings.soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_696e766f6b655f70726f63657373

    type cow_factory =
      Soma_callable_41b35cf017f120d7e5ebd0922e97c0b5caecaa866e407d368577665c383d0da5.t

    (** val cow_value : (unit, cow_factory) Soma_effect.callback **)

    let cow_value = Kernel_exec_clone_root_bindings.soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_636f775f76616c7565

    (** val invoke_cow :
        (unit, cow_factory -> proc -> proc -> bool) Soma_effect.callback **)

    let invoke_cow = Kernel_exec_clone_root_bindings.soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_696e766f6b655f636f77

    type ('f, 'o, 'p, 's, 'v) descriptor_effects =
      ('f, 'o, 'p, 's, 'v) Kernel_descriptor.effects

    type ('f, 'o, 'p, 's, 'v, 'a) descriptor_action =
      ('f, 'o, 'p, 's, 'v, 'a) Kernel_descriptor.descriptor_action

    type fd_factory =
      Soma_callable_f4dc48bc06f64a90b6470f7e8f89a4212a230909e38a073fcf34ba13b474cccc.t

    (** val fd_value : (unit, fd_factory) Soma_effect.callback **)

    let fd_value = Kernel_exec_clone_root_bindings.soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_66645f76616c7565

    (** val invoke_fd :
        (unit, fd_factory -> (int -> Uint63.t) option -> proc -> (descriptor,
        obj, pipe, sock, flow) descriptor_effects) Soma_effect.callback **)

    let invoke_fd = Kernel_exec_clone_root_bindings.soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_696e766f6b655f6664

    (** val descriptor_copy :
        (unit, Uint63.t -> descriptor -> (descriptor, obj, pipe, sock, flow,
        unit) descriptor_action) Soma_effect.callback **)

    let descriptor_copy = Kernel_exec_clone_root_bindings.soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_64657363726970746f725f636f7079

    (** val descriptor_perform :
        (unit, (descriptor, obj, pipe, sock, flow) descriptor_effects ->
        (descriptor, obj, pipe, sock, flow, unit) descriptor_action -> unit)
        Soma_effect.callback **)

    let descriptor_perform = Kernel_exec_clone_root_bindings.soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_64657363726970746f725f706572666f726d

    type exec_type = (proc, thread, node, image) effects

    type clone_type =
      (proc, thread, guest_context, unit Soma_handles.promise, unit wakeup)
      effects0

    (** val execute_entry :
        (unit, exec_type -> thread -> string -> string list -> string list ->
        Uint63.t Soma_handles.promise) Soma_effect.callback **)

    let execute_entry = Kernel_exec_clone_root_bindings.soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_657865637574655f656e747279

    (** val launch_entry :
        (unit, clone_type -> int -> int -> thread -> Uint63.t -> Uint63.t ->
        Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t Soma_handles.promise)
        Soma_effect.callback **)

    let launch_entry = Kernel_exec_clone_root_bindings.soma_native_6b65726e656c5f657865635f636c6f6e655f726f6f745f7072696d697469766573_6c61756e63685f656e747279

    (** val body :
        ((proc, thread, node, image) effects * ((thread -> string -> string list
        -> string list -> Uint63.t Soma_handles.promise) * ((proc, thread,
        guest_context, unit Soma_handles.promise, unit wakeup) effects0 * (thread
        -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t
        Soma_handles.promise)))) Soma_effect.entry **)

    let body =
      Soma_effect.export (Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic exec_entry), (Obj.magic ()))), (fun exec_entry0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic elf_entry),
        (Obj.magic ()))), (fun elf_entry0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic clone_entry), (Obj.magic ()))),
        (fun clone_entry0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic warn_entry), (Obj.magic ()))), (fun warn_entry0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic search_value),
        (Obj.magic ()))), (fun search_value0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic sp_value), (Obj.magic ()))),
        (fun sp_value0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic pc_value), (Obj.magic ()))), (fun pc_value0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic pstate_value),
        (Obj.magic ()))), (fun pstate_value0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic tls_value), (Obj.magic ()))),
        (fun tls_value0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic builtin_value), (Obj.magic ()))), (fun builtin_value0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic close_value),
        (Obj.magic ()))), (fun close_value0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic release_value), (Obj.magic ()))),
        (fun release_value0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic run_builtin_value), (Obj.magic ()))),
        (fun run_builtin_value0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic head_value), (Obj.magic ()))), (fun head_value0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic leave_value),
        (Obj.magic ()))), (fun leave_value0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic drop_value), (Obj.magic ()))),
        (fun drop_value0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic map_value), (Obj.magic ()))), (fun map_value0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic allocate_value),
        (Obj.magic ()))), (fun allocate_value0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic poke_value), (Obj.magic ()))),
        (fun poke_value0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic sync_value), (Obj.magic ()))), (fun sync_value0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic register_value),
        (Obj.magic ()))), (fun register_value0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic logger_value), (Obj.magic ()))),
        (fun logger_value0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic load_value), (Obj.magic ()))), (fun load_value0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic lookup_value),
        (Obj.magic ()))), (fun lookup_value0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic stack_value), (Obj.magic ()))),
        (fun stack_value0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic claim_value), (Obj.magic ()))), (fun claim_value0 ->
        Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic copy_context_value), (Obj.magic ()))),
        (fun copy_context_value0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic set_context_value), (Obj.magic ()))),
        (fun set_context_value0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic spawn_value), (Obj.magic ()))), (fun spawn_value0 ->
        Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic read_context_value), (Obj.magic ()))),
        (fun read_context_value0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic scope_value), (Obj.magic ()))), (fun scope_value0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic thread_value),
        (Obj.magic ()))), (fun thread_value0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic process_value), (Obj.magic ()))),
        (fun process_value0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic cow_value), (Obj.magic ()))), (fun cow_value0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic fd_value),
        (Obj.magic ()))), (fun fd_value0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic descriptor_copy),
        (Obj.magic ()))), (fun descriptor_copy0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic descriptor_perform),
        (Obj.magic ()))), (fun descriptor_perform0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic execute_entry), (Obj.magic ()))),
        (fun execute_entry0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic launch_entry), (Obj.magic ()))), (fun launch_entry0 ->
        Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic invoke_allocate), (Obj.magic ()))), (fun invoke_allocate0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic invoke_thread),
        (Obj.magic ()))), (fun invoke_thread0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic invoke_process),
        (Obj.magic ()))), (fun invoke_process0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic invoke_cow), (Obj.magic ()))),
        (fun invoke_cow0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic invoke_fd), (Obj.magic ()))), (fun invoke_fd0 ->
        let (load0, stack) =
          Obj.magic elf_entry0 load_value0 lookup_value0 stack_value0 claim_value0
        in
        let warn = Obj.magic warn_entry0 logger_value0 in
        let effects1 =
          Obj.magic exec_entry0 search_value0 sp_value0 pc_value0 pstate_value0
            tls_value0 builtin_value0 close_value0 release_value0
            run_builtin_value0 head_value0 leave_value0 drop_value0 (fun body0 ->
            Obj.magic scope_value0 None body0) load0 map_value0 stack
            (fun amount ->
            Obj.magic invoke_allocate0 allocate_value0 None amount) poke_value0
            sync_value0 register_value0 warn
        in
        let execute = fun thread0 path argv env ->
          Obj.magic execute_entry0 effects1 thread0 path argv env
        in
        let clone =
          Obj.magic clone_entry0 copy_context_value0 set_context_value0
            (fun process identifier context ->
            Obj.magic invoke_thread0 thread_value0 identifier process context)
            spawn_value0 (fun parent ->
            Obj.magic invoke_process0 process_value0 (Some parent) ())
            (fun target number fd ->
            let action = Obj.magic descriptor_copy0 number fd in
            let effects2 = Obj.magic invoke_fd0 fd_value0 None target in
            Obj.magic descriptor_perform0 effects2 action) (fun parent child ->
            Obj.magic invoke_cow0 cow_value0 parent child) read_context_value0
        in
        let launch = Obj.magic launch_entry0 clone sp_value0 tls_value0 in
        Soma_effect.return (effects1, (execute, (clone, launch))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))

    (** val soma_main :
        unit -> ((proc, thread, node, image) effects * ((thread -> string ->
        string list -> string list -> Uint63.t Soma_handles.promise) * ((proc,
        thread, guest_context, unit Soma_handles.promise, unit wakeup)
        effects0 * (thread -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t ->
        Uint63.t -> Uint63.t Soma_handles.promise)))) Soma_effect.entry **)

    let soma_main _ =
      body

  end in
  Checked.body
(* END SOMA GENERATED KERNEL EXEC CLONE ASSEMBLY *)

(* ---------------- epoll / poll ---------------- *)

module Events = Kernel_events
let events_effects =
  Kernel_event_providers.events_effects get_fd mkobj install_fd ts_ns mono_ns notify
    gen_of ready_mask epi_events poll_obj sleep_ns Guest.get_i32

(* ---------------- signals ----------------

   Synchronous signals (SIGILL from an undefined instruction, SIGSEGV from a
   data abort, ...) and queued asynchronous ones are delivered the Linux/arm64
   way: an rt_sigframe (siginfo + ucontext with the general and FP/SIMD
   registers) is built on the guest stack, or on its sigaltstack with
   SA_ONSTACK, and the thread resumes in the handler with lr = sa_restorer.
   rt_sigreturn restores the frame.  OpenSSL-style CPU probing (execute an
   instruction, catch SIGILL, siglongjmp) and Rust's stack-overflow handler
   depend on this. *)

let deliver, (sigreturn, deliver_pending) =
  Kernel_signal_provider.signal_api signal_memory
    (Kernel_signal_provider.for_thread proc_exit) Kernel_signal_provider.snapshot

(* sockaddr_in / sockaddr_in6 (v4-mapped) <-> dotted quad *)
let read_sockaddr, write_sockaddr =
  Socket_memory.addresses Socket_memory.perform Socket_memory.perform

module Network = Kernel_network
module Network_runtime = Kernel_network
let network_native = Kernel_network_provider.data_operations
let network_effects =
  Kernel_network_effects.for_thread (fun () -> assert false) trace
    mkobj install_fd get_fd Guest.set_u16 Guest.set_u32 Guest.get_u32 read_sockaddr write_sockaddr
    (Kernel_runtime_logging.log_denied Log.info) (Kernel_runtime_logging.log_connect Log.info)
    (Kernel_runtime_logging.log_connect_failed Log.info) (Kernel_runtime_logging.log_dns Log.info)
    notify Guest.peek Guest.get_u64 Guest.set_u64 obj_read obj_write sock_send

module Process_calls = Kernel_process_calls
module Process_calls_runtime = Kernel_process_calls.NativeBindings
let process_call_effects =
  Kernel_process_live.build_effects procs spawn_thread_ref console_tty init_pid trace init_exit
    Log.err Log.info Guest.set_u32 Guest.cstring_array thread_exit proc_exit do_execve wait_until
    new_proc mkobj install_fd Guest.ctx_new new_thread

(* ---------------- the system call table ---------------- *)

module Signal_calls = Kernel_signal_calls
module Signal_calls_runtime = Kernel_signal_calls
let signal_call_effects =
  Kernel_signal_provider.for_calls procs Mem.hi notify proc_exit Guest.peek Guest.poke Guest.memset
    Guest.get_u32 Guest.get_u64 Guest.set_u32 Guest.set_u64
    (Kernel_guest_services.suspend wait_until) Guest.get Guest.set
    deliver
    ts_ns sleep_ns sigreturn

let ret v = Lwt.return v
let nsys = Kernel_runtime_slots.unsupported ()

let futex_effects =
  Kernel_guest_services.futex Guest.get_u32 ts_ns mono_ns real_s Guest.tr
    Hashtbl.find_opt Hashtbl.replace Hashtbl.remove futexes set_wait_interrupt
    deliverable futex_wake Lwt.wait Lwt.map sleep_ns Lwt.pick Lwt.return
    Lwt.map Lwt.wakeup_later (==)

let system_effects =
  Kernel_guest_services.system real_s mono_ns ts_ns write_ts
    Guest.set_u64 Guest.set_u32 Guest.memset Mem.total_free Mirage_crypto_rng.generate
    Guest.poke uname_buf wait_until Lwt.pause

let syscall_path_log = Kernel_runtime_logging.log_path Log.info
let syscall_unsupported_log = Kernel_runtime_logging.log_unsupported Log.warn

(* BEGIN SOMA GENERATED KERNEL SYSCALL ROUTING *)
let (syscall_routes, syscall) =
  let module Checked : sig
    (* Generated from soma/kernel_routing_root.soma and its checked .exp; do not edit. *)

    type __ = Obj.t


    val __soma_brand_unit0 : < >


    val __soma_brand_bool : < >


    val __soma_brand_nat : < >


    val __soma_brand_option : < >


    val __soma_brand_prod : < >


    val __soma_brand_list : < >


    val __soma_brand_promise : < >


    val __soma_brand_deferred : < >


    val __soma_brand_reference : < >


    val __soma_brand_exception_value : < >


    val __soma_brand_ascii : < >


    val __soma_brand_string : < >


    val __soma_brand_callback : < >


    val __soma_brand_vector : < >


    val __soma_brand_text_buffer : < >


    val __soma_brand_table : < >


    val __soma_brand_triple : < >


    val __soma_brand_progress : < >


    val __soma_brand_program : < >
    val __soma_brand_entry : < >


    val __soma_brand_routes : < >

    type file_node = Vfs.node

    type terminal = Tty.t

    type flow = Net.flow

    type pipe =
      Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe

    type obj =
      Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj

    type okind =
      Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind

    type sock =
      Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock

    type epi =
      Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi

    type fd =
      Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.fd

    type 't wakeup = 't Lwt.u

    type proc =
      Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc

    type thread =
      Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread

    type guest_cstring =
      Soma_callable_5f5623b40863893eccb9f748757fdf89922823cc6d7dd475ed44d479697dcb86.t

    type seconds = float

    type bytes = Bytes.t

    type stack = Net.t

    type 'f file_native = 'f Kernel_filesystem.filesystem_intrinsics

    type network_native = Kernel_network.network_intrinsics

    type ('p, 't, 'n, 'o, 'd, 'h, 'f) file_completion =
      ('p, 't, 'n, 'o, 'd, 'h, 'f) Kernel_filesystem.filesystem_completion

    type ('p, 't, 'n, 'o, 'd, 'h, 'f, 'a) file_plan =
      ('p, 't, 'n, 'o, 'd, 'h, 'f, 'a) Kernel_filesystem.filesystem_action

    type ('p, 'd, 'o, 'n, 's, 'c, 'h, 'q, 'v, 'b, 'x) io_plan =
      ('p, 'd, 'o, 'n, 's, 'c, 'h, 'q, 'v, 'b, 'x) Kernel_sysio.action

    type ('d, 'o, 'p, 's, 'f, 'a) fd_plan =
      ('d, 'o, 'p, 's, 'f, 'a) Kernel_descriptor.descriptor_action

    type ('p, 'o, 'h, 'e, 'c, 'm, 'a) event_plan =
      ('p, 'o, 'h, 'e, 'c, 'm, 'a) Kernel_events.event_action

    type ('p, 'o, 'h, 'e, 'c, 'm) event_program =
      ('p, 'o, 'h, 'e, 'c, 'm) Kernel_events.event_program

    type process_call = Kernel_process_calls.process_call

    type ('p, 't, 'i) signal_plan = ('p, 't, 'i) Kernel_signal_calls.action

    type 'f system_plan = 'f Kernel_system.action

    type ('p, 'o, 'k, 'b, 'f, 'n, 'q, 's) network_plan =
      ('p, 'o, 'k, 'b, 'f, 'n, 'q, 's) Kernel_network.network_action

    type 'n mapping_plan = 'n Kernel_mapping.mapping_action

    type map_state = Kernel_mapping.mapping_state

    type ('p, 't, 'n, 'o, 'd, 'h, 'f) file_effects =
      ('p, 't, 'n, 'o, 'd, 'h, 'f) Kernel_filesystem.NativeBindings.effects

    type ('p, 'd, 'o, 'n, 's, 'c, 'h, 'q, 'v, 'b, 'x) io_effects =
      ('p, 'd, 'o, 'n, 's, 'c, 'h, 'q, 'v, 'b, 'x) Kernel_sysio.NativeBindings.effects

    type ('p, 't, 'i) signal_effects = ('p, 't, 'i) Kernel_signal_calls.effects

    type 'f system_effects = 'f Kernel_system.operations

    type ('p, 'o, 'k, 'b, 'f, 'n, 's) network_effects =
      ('p, 'o, 'k, 'b, 'f, 'n, 's) Kernel_network.NativeBindings.effects

    type 'n mapping_effects = 'n Kernel_mapping.effects

    type ('t, 'w) futex_effects = ('t, 'w) Kernel_wait.futex_operations

    type fd_factory =
      Soma_callable_bdff5029ba525e9f67c0e4f446260ef071e0f0509bc5137aeb2d3ec7b9d1fb11.t

    type event_factory =
      Soma_callable_97335ce7aabf279f4428be8e41d202953359399cfd4715122b3d7a956452c7aa.t

    type wait_factory =
      Soma_callable_a4361c0e8d885e53ad2c91878f293be63e4a961ac4adbb4e0ed70ecff02148a8.t

    type process_factory =
      Soma_callable_7d2c46207a927dad561e39eb00c079ab79dff500a07524d60304463f8b308123.t

    type kind =
      Soma_enum_854a6f3355eaf7c1366a33c094086aaa4c0dbdfd1126645189b5aacf0852936b.t

    type assembly_signature =
      (thread -> int -> Uint63.t) -> (Uint63.t -> Uint63.t Soma_handles.promise)
      -> bool Soma_handles.reference -> guest_cstring -> (proc -> thread ->
      Uint63.t -> string -> unit) -> seconds file_native -> ((int -> Uint63.t) ->
      (int -> string) -> (proc, thread, file_node, obj, (string, file_node)
      Soma_effect.table, terminal, seconds) file_effects) -> ((proc, thread,
      file_node, obj, (string, file_node) Soma_effect.table, terminal, seconds,
      string) file_plan -> string) -> (thread -> (int -> Uint63.t) -> (proc, fd,
      obj, file_node, (string * file_node) Soma_effect.vector option
      Soma_handles.reference, (string * file_node) Soma_effect.vector, (string,
      file_node) Soma_effect.table, pipe, Soma_effect.text_buffer option
      Soma_handles.reference, Soma_effect.text_buffer, bytes) io_effects) ->
      fd_factory -> event_factory -> wait_factory -> process_factory -> ((int ->
      Uint63.t) -> (proc, thread, unit -> unit) signal_effects) -> (thread ->
      (int -> Uint63.t) -> seconds system_effects) -> (thread -> (int ->
      Uint63.t) -> (proc, obj, sock, pipe, flow, stack, Soma_effect.text_buffer)
      network_effects) -> network_native -> (proc -> file_node mapping_effects)
      -> (proc -> map_state) -> (Uint63.t, (Uint63.t, Uint63.t, Uint63.t)
      Soma_effect.triple list) Soma_effect.table -> (Uint63.t ->
      ((Uint63.t * Uint63.t) * Uint63.t) list) -> (proc -> Uint63.t -> Uint63.t)
      -> (proc -> Uint63.t -> fd option) -> Uint63.t -> Uint63.t -> (thread ->
      Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t
      Soma_handles.promise) -> ((int -> Uint63.t) -> (thread, unit wakeup)
      futex_effects) -> (unit -> unit) -> (Uint63.t, unit) Soma_effect.table ->
      (proc -> Uint63.t -> unit) -> Uint63.t -> (proc, thread, Uint63.t
      Soma_handles.promise, (proc, thread, file_node, obj, (string, file_node)
      Soma_effect.table, terminal, seconds, (proc, thread, file_node, obj,
      (string, file_node) Soma_effect.table, terminal, seconds) file_completion)
      file_plan, (proc, fd, obj, file_node, (string * file_node)
      Soma_effect.vector option Soma_handles.reference, (string * file_node)
      Soma_effect.vector, (string, file_node) Soma_effect.table, pipe,
      Soma_effect.text_buffer option Soma_handles.reference,
      Soma_effect.text_buffer, bytes) io_plan, (fd, obj, pipe, sock, flow,
      Uint63.t) fd_plan, (proc, obj, (Uint63.t, epi) Soma_effect.table, epi,
      Uint63.t Soma_handles.reference, okind, Uint63.t) event_plan, (proc, obj,
      (Uint63.t, epi) Soma_effect.table, epi, Uint63.t Soma_handles.reference,
      okind, (proc, obj, (Uint63.t, epi) Soma_effect.table, epi, Uint63.t
      Soma_handles.reference, okind) event_program) event_plan, process_call,
      (proc, thread, unit -> unit) signal_plan, seconds system_plan, (proc, obj,
      sock, pipe, flow, stack, Uint63.t Soma_handles.promise,
      Soma_effect.text_buffer) network_plan, file_node mapping_plan, map_state)
      Soma_record_e967083c6d070c01d75880fee1e0c4680b960375322353ec8d61331cb1f7f24d.t

    type route_type =
      (proc, thread, Uint63.t Soma_handles.promise, (proc, thread, file_node,
      obj, (string, file_node) Soma_effect.table, terminal, seconds, (proc,
      thread, file_node, obj, (string, file_node) Soma_effect.table, terminal,
      seconds) file_completion) file_plan, (proc, fd, obj, file_node,
      (string * file_node) Soma_effect.vector option Soma_handles.reference,
      (string * file_node) Soma_effect.vector, (string, file_node)
      Soma_effect.table, pipe, Soma_effect.text_buffer option
      Soma_handles.reference, Soma_effect.text_buffer, bytes) io_plan, (fd, obj,
      pipe, sock, flow, Uint63.t) fd_plan, (proc, obj, (Uint63.t, epi)
      Soma_effect.table, epi, Uint63.t Soma_handles.reference, okind, Uint63.t)
      event_plan, (proc, obj, (Uint63.t, epi) Soma_effect.table, epi, Uint63.t
      Soma_handles.reference, okind, (proc, obj, (Uint63.t, epi)
      Soma_effect.table, epi, Uint63.t Soma_handles.reference, okind)
      event_program) event_plan, process_call, (proc, thread, unit -> unit)
      signal_plan, seconds system_plan, (proc, obj, sock, pipe, flow, stack,
      Uint63.t Soma_handles.promise, Soma_effect.text_buffer) network_plan,
      file_node mapping_plan, map_state)
      Soma_record_e967083c6d070c01d75880fee1e0c4680b960375322353ec8d61331cb1f7f24d.t

    val assemble : (unit, assembly_signature) Soma_effect.callback

    type registers_type = thread -> int -> Uint63.t

    val registers : (unit, registers_type) Soma_effect.callback

    type returned_type = Uint63.t -> Uint63.t Soma_handles.promise

    val returned : (unit, returned_type) Soma_effect.callback

    type tracing_type = bool Soma_handles.reference

    val tracing : (unit, tracing_type) Soma_effect.callback

    type cstring_type = guest_cstring

    val cstring : (unit, cstring_type) Soma_effect.callback

    type path_log_type = proc -> thread -> Uint63.t -> string -> unit

    val path_log : (unit, path_log_type) Soma_effect.callback

    type files_type = seconds file_native

    val files : (unit, files_type) Soma_effect.callback

    type file_config_type =
      (int -> Uint63.t) -> (int -> string) -> (proc, thread, file_node, obj,
      (string, file_node) Soma_effect.table, terminal, seconds) file_effects

    val file_config : (unit, file_config_type) Soma_effect.callback

    type file_perform_type =
      (proc, thread, file_node, obj, (string, file_node) Soma_effect.table,
      terminal, seconds, string) file_plan -> string

    val file_perform : (unit, file_perform_type) Soma_effect.callback

    type io_config_type =
      thread -> (int -> Uint63.t) -> (proc, fd, obj, file_node,
      (string * file_node) Soma_effect.vector option Soma_handles.reference,
      (string * file_node) Soma_effect.vector, (string, file_node)
      Soma_effect.table, pipe, Soma_effect.text_buffer option
      Soma_handles.reference, Soma_effect.text_buffer, bytes) io_effects

    val io_config : (unit, io_config_type) Soma_effect.callback

    type fd_config_type = fd_factory

    val fd_config : (unit, fd_config_type) Soma_effect.callback

    type event_config_type = event_factory

    val event_config : (unit, event_config_type) Soma_effect.callback

    type wait_type = wait_factory

    val wait : (unit, wait_type) Soma_effect.callback

    type process_config_type = process_factory

    val process_config : (unit, process_config_type) Soma_effect.callback

    type signal_config_type =
      (int -> Uint63.t) -> (proc, thread, unit -> unit) signal_effects

    val signal_config : (unit, signal_config_type) Soma_effect.callback

    type system_config_type =
      thread -> (int -> Uint63.t) -> seconds system_effects

    val system_config : (unit, system_config_type) Soma_effect.callback

    type network_config_type =
      thread -> (int -> Uint63.t) -> (proc, obj, sock, pipe, flow, stack,
      Soma_effect.text_buffer) network_effects

    val network_config : (unit, network_config_type) Soma_effect.callback

    type network_type = network_native

    val network : (unit, network_type) Soma_effect.callback

    type mapping_config_type = proc -> file_node mapping_effects

    val mapping_config : (unit, mapping_config_type) Soma_effect.callback

    type mapping_state_type = proc -> map_state

    val mapping_state : (unit, mapping_state_type) Soma_effect.callback

    type maps_type =
      (Uint63.t, (Uint63.t, Uint63.t, Uint63.t) Soma_effect.triple list)
      Soma_effect.table

    val maps : (unit, maps_type) Soma_effect.callback

    type ranges_type = Uint63.t -> ((Uint63.t * Uint63.t) * Uint63.t) list

    val ranges : (unit, ranges_type) Soma_effect.callback

    type close_type = proc -> Uint63.t -> Uint63.t

    val close : (unit, close_type) Soma_effect.callback

    type descriptor_type = proc -> Uint63.t -> fd option

    val descriptor : (unit, descriptor_type) Soma_effect.callback

    type capacity_type = Uint63.t

    val capacity : (unit, capacity_type) Soma_effect.callback

    type bad_descriptor_type = Uint63.t

    val bad_descriptor : (unit, bad_descriptor_type) Soma_effect.callback

    type clone_type =
      thread -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t ->
      Uint63.t Soma_handles.promise

    val clone : (unit, clone_type) Soma_effect.callback

    type futex_type = (int -> Uint63.t) -> (thread, unit wakeup) futex_effects

    val futex : (unit, futex_type) Soma_effect.callback

    type synchronize_type = unit -> unit

    val synchronize : (unit, synchronize_type) Soma_effect.callback

    type unsupported_type = (Uint63.t, unit) Soma_effect.table

    val unsupported : (unit, unsupported_type) Soma_effect.callback

    type unsupported_log_type = proc -> Uint63.t -> unit

    val unsupported_log : (unit, unsupported_log_type) Soma_effect.callback

    type unsupported_number_type = Uint63.t

    val unsupported_number : (unit, unsupported_number_type) Soma_effect.callback

    val classify :
      (unit, Uint63.t -> (int -> Uint63.t) -> Uint63.t -> kind)
      Soma_effect.callback

    val high_base : (unit, Uint63.t) Soma_effect.callback

    val high_top : (unit, Uint63.t) Soma_effect.callback

    val dispatch :
      (unit, route_type -> (Uint63.t -> (int -> Uint63.t) -> Uint63.t -> kind) ->
      Uint63.t -> Uint63.t -> thread -> Uint63.t -> Uint63.t
      Soma_handles.promise) Soma_effect.callback

    val body :
      ((proc, thread, Uint63.t Soma_handles.promise, (proc, thread, file_node,
      obj, (string, file_node) Soma_effect.table, terminal, seconds, (proc,
      thread, file_node, obj, (string, file_node) Soma_effect.table, terminal,
      seconds) file_completion) file_plan, (proc, fd, obj, file_node,
      (string * file_node) Soma_effect.vector option Soma_handles.reference,
      (string * file_node) Soma_effect.vector, (string, file_node)
      Soma_effect.table, pipe, Soma_effect.text_buffer option
      Soma_handles.reference, Soma_effect.text_buffer, bytes) io_plan, (fd, obj,
      pipe, sock, flow, Uint63.t) fd_plan, (proc, obj, (Uint63.t, epi)
      Soma_effect.table, epi, Uint63.t Soma_handles.reference, okind, Uint63.t)
      event_plan, (proc, obj, (Uint63.t, epi) Soma_effect.table, epi, Uint63.t
      Soma_handles.reference, okind, (proc, obj, (Uint63.t, epi)
      Soma_effect.table, epi, Uint63.t Soma_handles.reference, okind)
      event_program) event_plan, process_call, (proc, thread, unit -> unit)
      signal_plan, seconds system_plan, (proc, obj, sock, pipe, flow, stack,
      Uint63.t Soma_handles.promise, Soma_effect.text_buffer) network_plan,
      file_node mapping_plan, map_state)
      Soma_record_e967083c6d070c01d75880fee1e0c4680b960375322353ec8d61331cb1f7f24d.t * (thread
      -> Uint63.t -> Uint63.t Soma_handles.promise)) Soma_effect.entry

    val soma_main :
      unit -> ((proc, thread, Uint63.t Soma_handles.promise, (proc, thread,
      file_node, obj, (string, file_node) Soma_effect.table, terminal, seconds,
      (proc, thread, file_node, obj, (string, file_node) Soma_effect.table,
      terminal, seconds) file_completion) file_plan, (proc, fd, obj, file_node,
      (string * file_node) Soma_effect.vector option Soma_handles.reference,
      (string * file_node) Soma_effect.vector, (string, file_node)
      Soma_effect.table, pipe, Soma_effect.text_buffer option
      Soma_handles.reference, Soma_effect.text_buffer, bytes) io_plan, (fd, obj,
      pipe, sock, flow, Uint63.t) fd_plan, (proc, obj, (Uint63.t, epi)
      Soma_effect.table, epi, Uint63.t Soma_handles.reference, okind, Uint63.t)
      event_plan, (proc, obj, (Uint63.t, epi) Soma_effect.table, epi, Uint63.t
      Soma_handles.reference, okind, (proc, obj, (Uint63.t, epi)
      Soma_effect.table, epi, Uint63.t Soma_handles.reference, okind)
      event_program) event_plan, process_call, (proc, thread, unit -> unit)
      signal_plan, seconds system_plan, (proc, obj, sock, pipe, flow, stack,
      Uint63.t Soma_handles.promise, Soma_effect.text_buffer) network_plan,
      file_node mapping_plan, map_state)
      Soma_record_e967083c6d070c01d75880fee1e0c4680b960375322353ec8d61331cb1f7f24d.t * (thread
      -> Uint63.t -> Uint63.t Soma_handles.promise)) Soma_effect.entry

  end = struct
    module Kernel_routing_root_bindings = struct
      (* Generated by Soma (toplevel/somaOcamlBindings.ml). *)
      (* Each value that a .definition declares, at its declared type. *)

      (* native kernel_syscall_support_native.store_error *)
      let soma_native_6b65726e656c5f73797363616c6c5f737570706f72745f6e6174697665_73746f72655f6572726f72 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> Uint63.t -> unit) =
        fun a0 -> (fun (record : Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) value -> record.Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.serr <- value)

      (* native kernel_syscall_support_native.read_cstring *)
      let soma_native_6b65726e656c5f73797363616c6c5f737570706f72745f6e6174697665_726561645f63737472696e67 : ((Soma_callable_5f5623b40863893eccb9f748757fdf89922823cc6d7dd475ed44d479697dcb86.t) * ((Soma_nat.nat option) * (Uint63.t))) -> (string) =
        fun (a0, (a1, a2)) -> a0 ?max:a1 a2

      (* native kernel_syscall_support_native.other_view *)
      let soma_native_6b65726e656c5f73797363616c6c5f737570706f72745f6e6174697665_6f746865725f76696577 : (unit) -> (Kernel_socket.socket_view) =
        fun a0 -> Kernel_socket.Socket_other

      (* native kernel_syscall_support_native.perform_option *)
      let soma_native_6b65726e656c5f73797363616c6c5f737570706f72745f6e6174697665_706572666f726d5f6f7074696f6e : (unit) -> ((Uint63.t) Soma_callable_f31aefb71ca521fa901e6742cd24c1e5b8b8d1acfcdef5342e8581481877dbae.t) =
        fun a0 -> Kernel_socket_runtime.perform

      (* native kernel_syscall_support_native.choose_socket *)
      let soma_native_6b65726e656c5f73797363616c6c5f737570706f72745f6e6174697665_63686f6f73655f736f636b6574 : 'r. (unit) -> ((unit -> 'r) -> (unit -> 'r) -> (unit -> 'r) -> (unit -> 'r) -> (unit -> 'r) -> (Uint63.t -> 'r) -> (unit -> 'r) -> (unit -> 'r) -> (unit -> 'r) -> (unit -> 'r) -> (unit -> 'r) -> (unit -> 'r) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> 'r) -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind -> 'r) =
        fun a0 -> (fun handler0 handler1 handler2 handler3 handler4 handler5 handler6 handler7 handler8 handler9 handler10 handler11 handler12 value -> match value with | Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Reg _ -> handler0 () | Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Dirh _ -> handler1 () | Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Tty _ -> handler2 () | Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.PipeR _ -> handler3 () | Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.PipeW _ -> handler4 () | Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Sockpair { creator_pid = payload0; _ } -> handler5 payload0 | Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Event _ -> handler6 () | Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Epoll _ -> handler7 () | Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Timer _ -> handler8 () | Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Null -> handler9 () | Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Zero -> handler10 () | Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Rand -> handler11 () | Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Sock payload0 -> handler12 payload0)

      (* native kernel_syscall_support_native.read_ref *)
      let soma_native_6b65726e656c5f73797363616c6c5f737570706f72745f6e6174697665_726561645f726566 : 'a. (unit) -> ('a Soma_handles.reference -> 'a) =
        fun a0 -> Stdlib.( ! )

      (* native kernel_syscall_support_native.execute_path *)
      let soma_native_6b65726e656c5f73797363616c6c5f737570706f72745f6e6174697665_657865637574655f70617468 : (unit) -> (Kernel_envelope.path_effects -> Uint63.t -> string) =
        fun a0 -> Kernel_envelope.path_arg

      (* native kernel_syscall_support_native.get_option *)
      let soma_native_6b65726e656c5f73797363616c6c5f737570706f72745f6e6174697665_6765745f6f7074696f6e : (unit) -> (Kernel_socket.socket_view -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> (Uint63.t) Kernel_socket.socket_action) =
        fun a0 -> Kernel_socket.get_option

      (* native kernel_syscall_support_native.is_missing_noop *)
      let soma_native_6b65726e656c5f73797363616c6c5f737570706f72745f6e6174697665_69735f6d697373696e675f6e6f6f70 : (Kernel_envelope.noop_role) -> (bool) =
        fun a0 -> match a0 with Kernel_envelope.Noop_missing -> true | _ -> false

      (* native kernel_syscall_support_native.unimplemented *)
      let soma_native_6b65726e656c5f73797363616c6c5f737570706f72745f6e6174697665_756e696d706c656d656e746564 : (unit) -> (Kernel_envelope.unknown_effects -> Uint63.t -> Uint63.t) =
        fun a0 -> Kernel_envelope.unimplemented

      (* native kernel_syscall_support_native.unknown_fields *)
      let soma_native_6b65726e656c5f73797363616c6c5f737570706f72745f6e6174697665_756e6b6e6f776e5f6669656c6473 : ((unit -> bool) * ((unit -> unit) * (unit -> unit))) -> (Kernel_envelope.unknown_effects) =
        fun (a0, (a1, a2)) -> ({ Kernel_envelope.mem = a0; Kernel_envelope.replace = a1; Kernel_envelope.warn = a2 } : Kernel_envelope.unknown_effects)

      (* native kernel_syscall_support_native.socket_fields *)
      let soma_native_6b65726e656c5f73797363616c6c5f737570706f72745f6e6174697665_736f636b65745f6669656c6473 : 'd 's. ((Soma_nat.nat -> Uint63.t) * ((Uint63.t -> 'd option) * ((('d, 's, ('d, 's, Kernel_socket.socket_view, unit -> unit) Kernel_envelope.socket_action) Soma_callable_69abf2f934d7265d19d3b40593a1adfe9e518131d6cc8cd182c1edf1a593b1e8.t) * (('s -> Uint63.t) * (('s -> Uint63.t) * ((Uint63.t -> Kernel_socket.socket_view) * ((Uint63.t -> Uint63.t -> Kernel_socket.socket_view) * ((unit -> Kernel_socket.socket_view) * ((unit -> Kernel_socket.socket_view) * ((Kernel_envelope.noop_role -> unit -> unit) * (('s -> unit -> unit) * (Kernel_socket.socket_view -> (unit -> unit) -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t)))))))))))) -> (('d, 's, Kernel_socket.socket_view, unit -> unit) Kernel_envelope.socket_effects) =
        fun (a0, (a1, (a2, (a3, (a4, (a5, (a6, (a7, (a8, (a9, (a10, a11))))))))))) -> ({ Kernel_envelope.arg = a0; Kernel_envelope.lookup = a1; Kernel_envelope.inspect = a2; Kernel_envelope.error = a3; Kernel_envelope.kind = a4; Kernel_envelope.pair = a5; Kernel_envelope.internet_view = a6; Kernel_envelope.missing = a7; Kernel_envelope.other_view = a8; Kernel_envelope.noop = a9; Kernel_envelope.clear = a10; Kernel_envelope.perform = a11 } : ('d, 's, Kernel_socket.socket_view, unit -> unit) Kernel_envelope.socket_effects)

      (* native kernel_syscall_support_native.missing_view *)
      let soma_native_6b65726e656c5f73797363616c6c5f737570706f72745f6e6174697665_6d697373696e675f76696577 : (unit) -> (Kernel_socket.socket_view) =
        fun a0 -> Kernel_socket.Socket_missing

      (* native kernel_syscall_support_native.path_fields *)
      let soma_native_6b65726e656c5f73797363616c6c5f737570706f72745f6e6174697665_706174685f6669656c6473 : ((Soma_nat.nat -> Uint63.t) * ((Uint63.t -> string) * ((unit -> bool) * ((string -> unit) * (string -> string))))) -> (Kernel_envelope.path_effects) =
        fun (a0, (a1, (a2, (a3, a4)))) -> ({ Kernel_envelope.path_arg_read = a0; Kernel_envelope.cstring = a1; Kernel_envelope.trace = a2; Kernel_envelope.info = a3; Kernel_envelope.expand = a4 } : Kernel_envelope.path_effects)

      (* native kernel_syscall_support_native.socket_error *)
      let soma_native_6b65726e656c5f73797363616c6c5f737570706f72745f6e6174697665_736f636b65745f6572726f72 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> Uint63.t) =
        fun a0 -> (fun (record : Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) -> record.Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.serr)

      (* native kernel_syscall_support_native.perform_with *)
      let soma_native_6b65726e656c5f73797363616c6c5f737570706f72745f6e6174697665_706572666f726d5f77697468 : (((Uint63.t) Soma_callable_f31aefb71ca521fa901e6742cd24c1e5b8b8d1acfcdef5342e8581481877dbae.t) * (((string -> Uint63.t option) option) * (((unit -> unit) option) * ((Uint63.t) Kernel_socket.socket_action)))) -> (Uint63.t) =
        fun (a0, (a1, (a2, a3))) -> a0 ?parse:a1 ?clear_error:a2 a3

      (* native kernel_syscall_support_native.object_kind *)
      let soma_native_6b65726e656c5f73797363616c6c5f737570706f72745f6e6174697665_6f626a6563745f6b696e64 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind) =
        fun a0 -> (fun (record : Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj) -> record.Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.k)

      (* native kernel_syscall_support_native.is_other_noop *)
      let soma_native_6b65726e656c5f73797363616c6c5f737570706f72745f6e6174697665_69735f6f746865725f6e6f6f70 : (Kernel_envelope.noop_role) -> (bool) =
        fun a0 -> match a0 with Kernel_envelope.Noop_other -> true | _ -> false

      (* native kernel_syscall_support_native.descriptor_object *)
      let soma_native_6b65726e656c5f73797363616c6c5f737570706f72745f6e6174697665_64657363726970746f725f6f626a656374 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.fd -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj) =
        fun a0 -> (fun (record : Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.fd) -> record.Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj)

      (* native kernel_syscall_support_native.internet_view *)
      let soma_native_6b65726e656c5f73797363616c6c5f737570706f72745f6e6174697665_696e7465726e65745f76696577 : ((Uint63.t) * (Uint63.t)) -> (Kernel_socket.socket_view) =
        fun (a0, a1) -> Kernel_socket.Socket_internet (a0, a1)

      (* native kernel_syscall_support_native.pair_view *)
      let soma_native_6b65726e656c5f73797363616c6c5f737570706f72745f6e6174697665_706169725f76696577 : (Uint63.t) -> (Kernel_socket.socket_view) =
        fun a0 -> Kernel_socket.Socket_pair a0

      (* native kernel_syscall_support_native.socket_kind *)
      let soma_native_6b65726e656c5f73797363616c6c5f737570706f72745f6e6174697665_736f636b65745f6b696e64 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> Uint63.t) =
        fun a0 -> (fun (record : Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock) -> record.Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.stype)

      (* native kernel_syscall_support_native.label_inspector *)
      let soma_native_6b65726e656c5f73797363616c6c5f737570706f72745f6e6174697665_6c6162656c5f696e73706563746f72 : (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.fd -> (Uint63.t -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.fd, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, Kernel_socket.socket_view, unit -> unit) Kernel_envelope.socket_action) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.fd, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, Kernel_socket.socket_view, unit -> unit) Kernel_envelope.socket_action) -> (unit -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.fd, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, Kernel_socket.socket_view, unit -> unit) Kernel_envelope.socket_action) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.fd, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, Kernel_socket.socket_view, unit -> unit) Kernel_envelope.socket_action) -> ((Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.fd, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.fd, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, Kernel_socket.socket_view, unit -> unit) Kernel_envelope.socket_action) Soma_callable_69abf2f934d7265d19d3b40593a1adfe9e518131d6cc8cd182c1edf1a593b1e8.t) =
        fun a0 -> (fun value0 ~pair:value1 ~internet:value2 ~other:value3 -> a0 value0 value1 value2 value3)

      (* native kernel_syscall_support_native.borrow *)
      let soma_native_6b65726e656c5f73797363616c6c5f737570706f72745f6e6174697665_626f72726f77 : 'a 'r. (unit) -> (('a, 'r) Soma_effect.callback -> 'a -> 'r) =
        fun a0 -> Fun.id

      (* native kernel_syscall_support_native.execute_socket *)
      let soma_native_6b65726e656c5f73797363616c6c5f737570706f72745f6e6174697665_657865637574655f736f636b6574 : 'd 's. (unit) -> (('d, 's, Kernel_socket.socket_view, unit -> unit) Kernel_envelope.socket_effects -> Uint63.t) =
        fun a0 -> Kernel_envelope.getsockopt_with

      (* native kernel_syscall_providers_native.action_sigtimedwait *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f73696774696d656477616974 : (unit) -> (unit -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, unit -> unit) Kernel_signal_calls.action) =
        fun a0 -> Kernel_signal_calls.sys_sigtimedwait

      (* native kernel_syscall_providers_native.event_run *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_6576656e745f72756e : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (Uint63.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi) Soma_effect.table, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi, Uint63.t Soma_handles.reference, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind) Kernel_events.NativeBindings.effects -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (Uint63.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi) Soma_effect.table, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi, Uint63.t Soma_handles.reference, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, Uint63.t) Kernel_events.event_action -> Uint63.t) =
        fun a0 -> Kernel_events.native_perform

      (* native kernel_syscall_providers_native.system_run *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_73797374656d5f72756e : (unit) -> ((float) Kernel_system.operations -> (float) Kernel_system.action -> Uint63.t Soma_handles.promise) =
        fun a0 -> Kernel_system.run

      (* native kernel_syscall_providers_native.action_bind *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f62696e64 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Net.flow, Net.t, Uint63.t Soma_handles.promise, Soma_effect.text_buffer) Kernel_network.network_action) =
        fun a0 -> Kernel_network.sys_bind

      (* native kernel_syscall_providers_native.action_dup3 *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f64757033 : (unit) -> ((Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.fd, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, Net.flow, Uint63.t) Kernel_descriptor.descriptor_action) =
        fun a0 -> Kernel_descriptor.duplicate_to

      (* native kernel_syscall_providers_native.action_exit *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f65786974 : (unit) -> (Kernel_process_calls.process_call) =
        fun a0 -> Kernel_process_calls.Call_exit

      (* native kernel_syscall_providers_native.action_pipe *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f70697065 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.fd, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Vfs.node, (string * Vfs.node) Soma_effect.vector option Soma_handles.reference, (string * Vfs.node) Soma_effect.vector, (string, Vfs.node) Soma_effect.table, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_effect.text_buffer option Soma_handles.reference, Soma_effect.text_buffer, Bytes.t) Kernel_sysio.action) =
        fun a0 -> Kernel_sysio.sys_pipe

      (* native kernel_syscall_providers_native.action_read *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f72656164 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.fd, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Vfs.node, (string * Vfs.node) Soma_effect.vector option Soma_handles.reference, (string * Vfs.node) Soma_effect.vector, (string, Vfs.node) Soma_effect.table, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_effect.text_buffer option Soma_handles.reference, Soma_effect.text_buffer, Bytes.t) Kernel_sysio.action) =
        fun a0 -> Kernel_sysio.sys_read

      (* native kernel_syscall_providers_native.action_seek *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f7365656b : (unit) -> ((Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.fd, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, Net.flow, Uint63.t) Kernel_descriptor.descriptor_action) =
        fun a0 -> Kernel_descriptor.seek

      (* native kernel_syscall_providers_native.action_stat *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f73746174 : (unit) -> ((float) Kernel_filesystem.filesystem_intrinsics -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Vfs.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (string, Vfs.node) Soma_effect.table, Tty.t, float, (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Vfs.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (string, Vfs.node) Soma_effect.table, Tty.t, float) Kernel_filesystem.filesystem_completion) Kernel_filesystem.filesystem_action) =
        fun a0 -> Kernel_filesystem.sys_stat

      (* native kernel_syscall_providers_native.action_sigaltstack *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f736967616c74737461636b : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, unit -> unit) Kernel_signal_calls.action) =
        fun a0 -> Kernel_signal_calls.sys_sigaltstack

      (* native kernel_syscall_providers_native.action_vector_io *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f766563746f725f696f : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> bool -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.fd, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Vfs.node, (string * Vfs.node) Soma_effect.vector option Soma_handles.reference, (string * Vfs.node) Soma_effect.vector, (string, Vfs.node) Soma_effect.table, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_effect.text_buffer option Soma_handles.reference, Soma_effect.text_buffer, Bytes.t) Kernel_sysio.action) =
        fun a0 -> Kernel_sysio.sys_vector

      (* native kernel_syscall_providers_native.expand_path *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_657870616e645f70617468 : (unit) -> ((float) Kernel_filesystem.filesystem_intrinsics -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> string -> (string -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Vfs.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (string, Vfs.node) Soma_effect.table, Tty.t, float, string) Kernel_filesystem.filesystem_action) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Vfs.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (string, Vfs.node) Soma_effect.table, Tty.t, float, string) Kernel_filesystem.filesystem_action) =
        fun a0 -> Kernel_filesystem.expand_path

      (* native kernel_syscall_providers_native.action_sigaction *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f736967616374696f6e : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, unit -> unit) Kernel_signal_calls.action) =
        fun a0 -> Kernel_signal_calls.sys_sigaction

      (* native kernel_syscall_providers_native.action_unlink_at *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f756e6c696e6b5f6174 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Vfs.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (string, Vfs.node) Soma_effect.table, Tty.t, float, (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Vfs.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (string, Vfs.node) Soma_effect.table, Tty.t, float) Kernel_filesystem.filesystem_completion) Kernel_filesystem.filesystem_action) =
        fun a0 -> Kernel_filesystem.sys_unlink

      (* native kernel_syscall_providers_native.action_sigreturn *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f73696772657475726e : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, unit -> unit) Kernel_signal_calls.action) =
        fun a0 -> Kernel_signal_calls.sys_sigreturn

      (* native kernel_syscall_providers_native.signed32 *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_7369676e65643332 : (unit) -> (Uint63.t -> Uint63.t) =
        fun a0 -> Kernel_policy.s32

      (* native kernel_syscall_providers_native.remember *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_72656d656d626572 : (unit) -> ((Uint63.t, unit) Soma_effect.table -> Uint63.t -> unit -> unit) =
        fun a0 -> Hashtbl.replace

      (* native kernel_syscall_providers_native.action_message_io *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f6d6573736167655f696f : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> bool -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Net.flow, Net.t, Uint63.t Soma_handles.promise, Soma_effect.text_buffer) Kernel_network.network_action) =
        fun a0 -> Kernel_network.sys_message_io

      (* native kernel_syscall_providers_native.events_with *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_6576656e74735f77697468 : ((Soma_callable_97335ce7aabf279f4428be8e41d202953359399cfd4715122b3d7a956452c7aa.t) * (((Soma_nat.nat -> Uint63.t) option) * (((Uint63.t -> (unit, Uint63.t option) Soma_effect.callback -> (Uint63.t) Kernel_events.reply Soma_handles.promise) option) * (unit)))) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (Uint63.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi) Soma_effect.table, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi, Uint63.t Soma_handles.reference, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind) Kernel_events.NativeBindings.effects) =
        fun (a0, (a1, (a2, a3))) -> a0 ?arg:a1 ?wait:a2 a3

      (* native kernel_syscall_providers_native.action_pselect *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f7073656c656374 : (unit) -> (unit -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (Uint63.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi) Soma_effect.table, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi, Uint63.t Soma_handles.reference, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (Uint63.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi) Soma_effect.table, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi, Uint63.t Soma_handles.reference, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind) Kernel_events.event_program) Kernel_events.event_action) =
        fun a0 -> Kernel_events.sys_pselect

      (* native kernel_syscall_providers_native.action_timer_get *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f74696d65725f676574 : (unit) -> (unit -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (Uint63.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi) Soma_effect.table, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi, Uint63.t Soma_handles.reference, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, Uint63.t) Kernel_events.event_action) =
        fun a0 -> Kernel_events.sys_timer_get

      (* native kernel_syscall_providers_native.action_timer_set *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f74696d65725f736574 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (Uint63.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi) Soma_effect.table, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi, Uint63.t Soma_handles.reference, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, Uint63.t) Kernel_events.event_action) =
        fun a0 -> Kernel_events.sys_timer_set

      (* native kernel_syscall_providers_native.action_exit_group *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f657869745f67726f7570 : (unit) -> (Kernel_process_calls.process_call) =
        fun a0 -> Kernel_process_calls.Call_exit_group

      (* native kernel_syscall_providers_native.process_with *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_70726f636573735f77697468 : ((Soma_callable_7d2c46207a927dad561e39eb00c079ab79dff500a07524d60304463f8b308123.t) * ((Soma_nat.nat -> Uint63.t) * (Soma_nat.nat -> string))) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Uint63.t, Tty.t) Kernel_process_calls.NativeBindings.effects) =
        fun (a0, (a1, a2)) -> a0 ~arg:a1 ~path:a2

      (* native kernel_syscall_providers_native.syscall_unknown *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_73797363616c6c5f756e6b6e6f776e : (unit) -> (((Uint63.t, unit) Soma_effect.table -> Uint63.t -> bool) -> ((Uint63.t, unit) Soma_effect.table -> Uint63.t -> unit -> unit) -> (Uint63.t, unit) Soma_effect.table -> Uint63.t -> Uint63.t -> (unit -> unit) -> Uint63.t) =
        fun a0 -> Kernel_syscall_support.unknown_provider

      (* native kernel_syscall_providers_native.native_unmap *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_6e61746976655f756e6d6170 : (unit) -> ((unit -> ((Uint63.t * Uint63.t) * Uint63.t) list) -> (Soma_nat.nat -> Uint63.t) -> (((Uint63.t * Uint63.t) * Uint63.t) list -> Uint63.t -> Uint63.t -> (Vfs.node) Kernel_mapping.mapping_action) -> (unit -> (Vfs.node) Kernel_mapping.effects) -> ((Vfs.node) Kernel_mapping.effects -> (Vfs.node) Kernel_mapping.mapping_action -> Uint63.t Soma_handles.promise) -> Uint63.t Soma_handles.promise) =
        fun a0 -> Kernel_small.native_unmap

      (* native kernel_syscall_providers_native.action_access_at *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f6163636573735f6174 : (unit) -> ((float) Kernel_filesystem.filesystem_intrinsics -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Vfs.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (string, Vfs.node) Soma_effect.table, Tty.t, float, (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Vfs.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (string, Vfs.node) Soma_effect.table, Tty.t, float) Kernel_filesystem.filesystem_completion) Kernel_filesystem.filesystem_action) =
        fun a0 -> Kernel_filesystem.sys_access

      (* native kernel_syscall_providers_native.action_clock_getres *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f636c6f636b5f676574726573 : (unit) -> (unit -> (float) Kernel_system.action) =
        fun a0 -> Kernel_system.clock_getres

      (* native kernel_syscall_providers_native.map_high_madvise *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_6d61705f686967685f6d616476697365 : (unit) -> (Kernel_mapping.mapping_state -> Uint63.t -> Uint63.t -> Uint63.t -> (Vfs.node) Kernel_mapping.mapping_action) =
        fun a0 -> Kernel_mapping.high_madvise

      (* native kernel_syscall_providers_native.action_rename_at *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f72656e616d655f6174 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Vfs.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (string, Vfs.node) Soma_effect.table, Tty.t, float, (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Vfs.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (string, Vfs.node) Soma_effect.table, Tty.t, float) Kernel_filesystem.filesystem_completion) Kernel_filesystem.filesystem_action) =
        fun a0 -> Kernel_filesystem.sys_rename

      (* native kernel_syscall_providers_native.fd_with *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_66645f77697468 : ((Soma_callable_bdff5029ba525e9f67c0e4f446260ef071e0f0509bc5137aeb2d3ec7b9d1fb11.t) * (((Soma_nat.nat -> Uint63.t) option) * (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc))) -> ((Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.fd, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, Net.flow) Kernel_descriptor.effects) =
        fun (a0, (a1, a2)) -> a0 ?arg:a1 a2

      (* native kernel_syscall_providers_native.action_setpgid *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f73657470676964 : (unit) -> (Kernel_process_calls.process_call) =
        fun a0 -> Kernel_process_calls.Call_setpgid

      (* native kernel_syscall_providers_native.map_high_munmap *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_6d61705f686967685f6d756e6d6170 : (unit) -> (Kernel_mapping.mapping_state -> Uint63.t -> Uint63.t -> (Vfs.node) Kernel_mapping.mapping_action) =
        fun a0 -> Kernel_mapping.high_munmap

      (* native kernel_syscall_providers_native.mapping_run *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_6d617070696e675f72756e : (unit) -> ((Vfs.node) Kernel_mapping.effects -> (Vfs.node) Kernel_mapping.mapping_action -> Uint63.t Soma_handles.promise) =
        fun a0 -> Kernel_mapping.perform

      (* native kernel_syscall_providers_native.action_getdents *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f67657464656e7473 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.fd, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Vfs.node, (string * Vfs.node) Soma_effect.vector option Soma_handles.reference, (string * Vfs.node) Soma_effect.vector, (string, Vfs.node) Soma_effect.table, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_effect.text_buffer option Soma_handles.reference, Soma_effect.text_buffer, Bytes.t) Kernel_sysio.action) =
        fun a0 -> Kernel_sysio.sys_getdents

      (* native kernel_syscall_providers_native.action_getlimit *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f6765746c696d6974 : (unit) -> (bool -> (float) Kernel_system.action) =
        fun a0 -> Kernel_system.getlimit

      (* native kernel_syscall_providers_native.action_getresid *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f6765747265736964 : (unit) -> (Kernel_process_calls.process_call) =
        fun a0 -> Kernel_process_calls.Call_getresid

      (* native kernel_syscall_providers_native.action_getusage *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f6765747573616765 : (unit) -> (unit -> (float) Kernel_system.action) =
        fun a0 -> Kernel_system.getusage

      (* native kernel_syscall_providers_native.action_affinity *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f616666696e697479 : (unit) -> (unit -> (float) Kernel_system.action) =
        fun a0 -> Kernel_system.affinity

      (* native kernel_syscall_providers_native.action_stat_at *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f737461745f6174 : (unit) -> ((float) Kernel_filesystem.filesystem_intrinsics -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> bool -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Vfs.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (string, Vfs.node) Soma_effect.table, Tty.t, float, (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Vfs.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (string, Vfs.node) Soma_effect.table, Tty.t, float) Kernel_filesystem.filesystem_completion) Kernel_filesystem.filesystem_action) =
        fun a0 -> Kernel_filesystem.sys_stat_at

      (* native kernel_syscall_providers_native.action_sysinfo *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f737973696e666f : (unit) -> (unit -> (float) Kernel_system.action) =
        fun a0 -> Kernel_system.sysinfo

      (* native kernel_syscall_providers_native.file_run *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_66696c655f72756e : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Vfs.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (string, Vfs.node) Soma_effect.table, Tty.t, float) Kernel_filesystem.NativeBindings.effects -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Vfs.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (string, Vfs.node) Soma_effect.table, Tty.t, float, (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Vfs.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (string, Vfs.node) Soma_effect.table, Tty.t, float) Kernel_filesystem.filesystem_completion) Kernel_filesystem.filesystem_action -> Uint63.t Soma_handles.promise) =
        fun a0 -> Kernel_filesystem.native_syscall

      (* native kernel_syscall_providers_native.action_epoll_wait *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f65706f6c6c5f77616974 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> bool -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (Uint63.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi) Soma_effect.table, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi, Uint63.t Soma_handles.reference, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (Uint63.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi) Soma_effect.table, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi, Uint63.t Soma_handles.reference, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind) Kernel_events.event_program) Kernel_events.event_action) =
        fun a0 -> Kernel_events.sys_epoll_wait

      (* native kernel_syscall_providers_native.action_invalid_sigprocmask *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f696e76616c69645f73696770726f636d61736b : (unit) -> (Uint63.t -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, unit -> unit) Kernel_signal_calls.action) =
        fun a0 -> Kernel_signal_calls.sys_invalid_sigprocmask

      (* native kernel_syscall_providers_native.action_symlink_at *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f73796d6c696e6b5f6174 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Vfs.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (string, Vfs.node) Soma_effect.table, Tty.t, float, (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Vfs.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (string, Vfs.node) Soma_effect.table, Tty.t, float) Kernel_filesystem.filesystem_completion) Kernel_filesystem.filesystem_action) =
        fun a0 -> Kernel_filesystem.sys_symlink

      (* native kernel_syscall_providers_native.map_dontneed *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_6d61705f646f6e746e656564 : (unit) -> (Kernel_mapping.mapping_state -> Uint63.t -> Uint63.t -> (Vfs.node) Kernel_mapping.mapping_action) =
        fun a0 -> Kernel_mapping.dontneed

      (* native kernel_syscall_providers_native.action_recvfrom *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f7265637666726f6d : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Net.flow, Net.t, Uint63.t Soma_handles.promise, Soma_effect.text_buffer) Kernel_network.network_action) =
        fun a0 -> Kernel_network.sys_recvfrom

      (* native kernel_syscall_providers_native.syscall_socket *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_73797363616c6c5f736f636b6574 : (unit) -> (unit -> (Soma_nat.nat -> Uint63.t) -> (Uint63.t -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.fd option) -> Uint63.t) =
        fun a0 -> Kernel_syscall_support.socket_provider

      (* native kernel_syscall_providers_native.wait_with *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_776169745f77697468 : ((Soma_callable_a4361c0e8d885e53ad2c91878f293be63e4a961ac4adbb4e0ed70ecff02148a8.t) * ((Uint63.t option) * ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) * ((unit, Uint63.t option) Soma_effect.callback)))) -> ((Uint63.t) Kernel_events.reply Soma_handles.promise) =
        fun (a0, (a1, (a2, a3))) -> a0 ?deadline:a1 a2 a3

      (* native kernel_syscall_providers_native.process_run *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_70726f636573735f72756e : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Uint63.t, Tty.t) Kernel_process_calls.NativeBindings.effects -> Kernel_process_calls.process_call -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t Soma_handles.promise) =
        fun a0 -> Kernel_process_calls.native_run

      (* native kernel_syscall_providers_native.action_epoll_create *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f65706f6c6c5f637265617465 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (Uint63.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi) Soma_effect.table, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi, Uint63.t Soma_handles.reference, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, Uint63.t) Kernel_events.event_action) =
        fun a0 -> Kernel_events.sys_epoll_create

      (* native kernel_syscall_providers_native.finish_path *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_66696e6973685f70617468 : (string) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Vfs.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (string, Vfs.node) Soma_effect.table, Tty.t, float, string) Kernel_filesystem.filesystem_action) =
        fun a0 -> Kernel_filesystem.Fs_done a0

      (* native kernel_syscall_providers_native.action_set_tid_address *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f7365745f7469645f61646472657373 : (unit) -> (Kernel_process_calls.process_call) =
        fun a0 -> Kernel_process_calls.Call_set_tid

      (* native kernel_syscall_providers_native.action_sigpending *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f73696770656e64696e67 : (unit) -> (unit -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, unit -> unit) Kernel_signal_calls.action) =
        fun a0 -> Kernel_signal_calls.sys_sigpending

      (* native kernel_syscall_providers_native.action_mkdir_at *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f6d6b6469725f6174 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Vfs.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (string, Vfs.node) Soma_effect.table, Tty.t, float, (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Vfs.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (string, Vfs.node) Soma_effect.table, Tty.t, float) Kernel_filesystem.filesystem_completion) Kernel_filesystem.filesystem_action) =
        fun a0 -> Kernel_filesystem.sys_mkdir

      (* native kernel_syscall_providers_native.native_flatten *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_6e61746976655f666c617474656e : (unit) -> ((((Uint63.t * Uint63.t) * Uint63.t) list -> ((Uint63.t * Uint63.t) * Uint63.t) list -> ((Uint63.t * Uint63.t) * Uint63.t) list) -> ((Uint63.t -> (Uint63.t * Uint63.t * Uint63.t) list -> ((Uint63.t * Uint63.t) * Uint63.t) list -> ((Uint63.t * Uint63.t) * Uint63.t) list) -> ((Uint63.t * Uint63.t) * Uint63.t) list -> ((Uint63.t * Uint63.t) * Uint63.t) list) -> (Uint63.t -> ((Uint63.t * Uint63.t) * Uint63.t) list) -> ((Uint63.t * Uint63.t) * Uint63.t) list) =
        fun a0 -> Kernel_small.native_flatten

      (* native kernel_syscall_providers_native.action_readlink_at *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f726561646c696e6b5f6174 : (unit) -> ((float) Kernel_filesystem.filesystem_intrinsics -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Vfs.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (string, Vfs.node) Soma_effect.table, Tty.t, float, (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Vfs.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (string, Vfs.node) Soma_effect.table, Tty.t, float) Kernel_filesystem.filesystem_completion) Kernel_filesystem.filesystem_action) =
        fun a0 -> Kernel_filesystem.sys_readlink

      (* native kernel_syscall_providers_native.action_getgroups *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f67657467726f757073 : (unit) -> (Kernel_process_calls.process_call) =
        fun a0 -> Kernel_process_calls.Call_getgroups

      (* native kernel_syscall_providers_native.action_getrandom *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f67657472616e646f6d : (unit) -> (unit -> (float) Kernel_system.action) =
        fun a0 -> Kernel_system.getrandom

      (* native kernel_syscall_providers_native.flock *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_666c6f636b : (unit) -> ((Soma_nat.nat -> Uint63.t) -> (Uint63.t -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.fd option) -> Uint63.t -> Uint63.t) =
        fun a0 -> Kernel_small.flock

      (* native kernel_syscall_providers_native.map_brk *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_6d61705f62726b : (unit) -> (Kernel_mapping.mapping_state -> Uint63.t -> (Vfs.node) Kernel_mapping.mapping_action) =
        fun a0 -> Kernel_mapping.brk

      (* native kernel_syscall_providers_native.owner *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_6f776e6572 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) =
        fun a0 -> (fun (record : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) -> record.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc)

      (* native kernel_syscall_providers_native.action_connect *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f636f6e6e656374 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Net.flow, Net.t, Uint63.t Soma_handles.promise, Soma_effect.text_buffer) Kernel_network.network_action) =
        fun a0 -> Kernel_network.sys_connect

      (* native kernel_syscall_providers_native.action_clock_gettime *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f636c6f636b5f67657474696d65 : (unit) -> (unit -> (float) Kernel_system.action) =
        fun a0 -> Kernel_system.clock_gettime

      (* native kernel_syscall_providers_native.futex_run *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_66757465785f72756e : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u) Kernel_wait.futex_operations -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Uint63.t Soma_handles.promise) =
        fun a0 -> Kernel_wait.futex

      (* native kernel_syscall_providers_native.action_sigsuspend *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f73696773757370656e64 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, unit -> unit) Kernel_signal_calls.action) =
        fun a0 -> Kernel_signal_calls.sys_sigsuspend

      (* native kernel_syscall_providers_native.action_chdir *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f6368646972 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Vfs.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (string, Vfs.node) Soma_effect.table, Tty.t, float, (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Vfs.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (string, Vfs.node) Soma_effect.table, Tty.t, float) Kernel_filesystem.filesystem_completion) Kernel_filesystem.filesystem_action) =
        fun a0 -> Kernel_filesystem.sys_chdir

      (* native kernel_syscall_providers_native.action_fcntl *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f66636e746c : (unit) -> (Uint63.t -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.fd, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, Net.flow, Uint63.t) Kernel_descriptor.descriptor_action) =
        fun a0 -> Kernel_descriptor.control

      (* native kernel_syscall_providers_native.action_ioctl *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f696f63746c : (unit) -> (unit -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.fd, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, Net.flow, Uint63.t) Kernel_descriptor.descriptor_action) =
        fun a0 -> Kernel_descriptor.ioctl

      (* native kernel_syscall_providers_native.action_memfd *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f6d656d6664 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Vfs.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (string, Vfs.node) Soma_effect.table, Tty.t, float, (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Vfs.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (string, Vfs.node) Soma_effect.table, Tty.t, float) Kernel_filesystem.filesystem_completion) Kernel_filesystem.filesystem_action) =
        fun a0 -> Kernel_filesystem.sys_memfd

      (* native kernel_syscall_providers_native.action_ppoll *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f70706f6c6c : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (Uint63.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi) Soma_effect.table, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi, Uint63.t Soma_handles.reference, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (Uint63.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi) Soma_effect.table, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi, Uint63.t Soma_handles.reference, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind) Kernel_events.event_program) Kernel_events.event_action) =
        fun a0 -> Kernel_events.sys_ppoll

      (* native kernel_syscall_providers_native.action_prctl *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f707263746c : (unit) -> (Kernel_process_calls.process_call) =
        fun a0 -> Kernel_process_calls.Call_prctl

      (* native kernel_syscall_providers_native.action_times *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f74696d6573 : (unit) -> (unit -> (float) Kernel_system.action) =
        fun a0 -> Kernel_system.times

      (* native kernel_syscall_providers_native.action_umask *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f756d61736b : (unit) -> (Kernel_process_calls.process_call) =
        fun a0 -> Kernel_process_calls.Call_umask

      (* native kernel_syscall_providers_native.action_uname *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f756e616d65 : (unit) -> (unit -> (float) Kernel_system.action) =
        fun a0 -> Kernel_system.uname

      (* native kernel_syscall_providers_native.action_wait4 *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f7761697434 : (unit) -> (Kernel_process_calls.process_call) =
        fun a0 -> Kernel_process_calls.Call_wait4

      (* native kernel_syscall_providers_native.action_write *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f7772697465 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.fd, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Vfs.node, (string * Vfs.node) Soma_effect.vector option Soma_handles.reference, (string * Vfs.node) Soma_effect.vector, (string, Vfs.node) Soma_effect.table, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_effect.text_buffer option Soma_handles.reference, Soma_effect.text_buffer, Bytes.t) Kernel_sysio.action) =
        fun a0 -> Kernel_sysio.sys_write

      (* native kernel_syscall_providers_native.action_yield *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f7969656c64 : (unit) -> (unit -> (float) Kernel_system.action) =
        fun a0 -> Kernel_system.yield

      (* native kernel_syscall_providers_native.syscall_path *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_73797363616c6c5f70617468 : (unit) -> (Soma_callable_5f5623b40863893eccb9f748757fdf89922823cc6d7dd475ed44d479697dcb86.t -> bool Soma_handles.reference -> (string -> unit) -> (string -> string) -> (Soma_nat.nat -> Uint63.t) -> Soma_nat.nat -> string) =
        fun a0 -> Kernel_syscall_support.path_provider

      (* native kernel_syscall_providers_native.action_sockname *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f736f636b6e616d65 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> bool -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Net.flow, Net.t, Uint63.t Soma_handles.promise, Soma_effect.text_buffer) Kernel_network.network_action) =
        fun a0 -> Kernel_network.sys_sockname

      (* native kernel_syscall_providers_native.action_truncate *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f7472756e63617465 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Vfs.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (string, Vfs.node) Soma_effect.table, Tty.t, float, (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Vfs.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (string, Vfs.node) Soma_effect.table, Tty.t, float) Kernel_filesystem.filesystem_completion) Kernel_filesystem.filesystem_action) =
        fun a0 -> Kernel_filesystem.sys_truncate

      (* native kernel_syscall_providers_native.signal_run *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_7369676e616c5f72756e : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, unit -> unit) Kernel_signal_calls.effects -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, unit -> unit) Kernel_signal_calls.action -> Uint63.t Soma_handles.promise) =
        fun a0 -> Kernel_signal_calls.perform

      (* native kernel_syscall_providers_native.action_nanosleep *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f6e616e6f736c656570 : (unit) -> (unit -> (float) Kernel_system.action) =
        fun a0 -> Kernel_system.nanosleep

      (* native kernel_syscall_providers_native.action_eventfd *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f6576656e746664 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (Uint63.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi) Soma_effect.table, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi, Uint63.t Soma_handles.reference, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, Uint63.t) Kernel_events.event_action) =
        fun a0 -> Kernel_events.sys_eventfd

      (* native kernel_syscall_providers_native.rev_append *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_7265765f617070656e64 : (unit) -> (((Uint63.t * Uint63.t) * Uint63.t) list -> ((Uint63.t * Uint63.t) * Uint63.t) list -> ((Uint63.t * Uint63.t) * Uint63.t) list) =
        fun a0 -> List.rev_append

      (* native kernel_syscall_providers_native.action_gettimeofday *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f67657474696d656f66646179 : (unit) -> (unit -> (float) Kernel_system.action) =
        fun a0 -> Kernel_system.gettimeofday

      (* native kernel_syscall_providers_native.action_getpgid *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f67657470676964 : (unit) -> (Kernel_process_calls.process_call) =
        fun a0 -> Kernel_process_calls.Call_getpgid

      (* native kernel_syscall_providers_native.action_getppid *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f67657470706964 : (unit) -> (Kernel_process_calls.process_call) =
        fun a0 -> Kernel_process_calls.Call_getppid

      (* native kernel_syscall_providers_native.network_run *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_6e6574776f726b5f72756e : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Net.flow, Net.t, Soma_effect.text_buffer) Kernel_network.NativeBindings.effects -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Net.flow, Net.t, Uint63.t Soma_handles.promise, Soma_effect.text_buffer) Kernel_network.network_action -> Uint63.t Soma_handles.promise) =
        fun a0 -> Kernel_network.perform

      (* native kernel_syscall_providers_native.descriptor_run *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_64657363726970746f725f72756e : (unit) -> ((Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.fd, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, Net.flow) Kernel_descriptor.effects -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.fd, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, Net.flow, Uint63.t) Kernel_descriptor.descriptor_action -> Uint63.t) =
        fun a0 -> Kernel_descriptor.perform

      (* native kernel_syscall_providers_native.action_positional_io *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f706f736974696f6e616c5f696f : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> bool -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.fd, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Vfs.node, (string * Vfs.node) Soma_effect.vector option Soma_handles.reference, (string * Vfs.node) Soma_effect.vector, (string, Vfs.node) Soma_effect.table, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_effect.text_buffer option Soma_handles.reference, Soma_effect.text_buffer, Bytes.t) Kernel_sysio.action) =
        fun a0 -> Kernel_sysio.sys_positional

      (* native kernel_syscall_providers_native.action_fchdir *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f666368646972 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Vfs.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (string, Vfs.node) Soma_effect.table, Tty.t, float, (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Vfs.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (string, Vfs.node) Soma_effect.table, Tty.t, float) Kernel_filesystem.filesystem_completion) Kernel_filesystem.filesystem_action) =
        fun a0 -> Kernel_filesystem.sys_fchdir

      (* native kernel_syscall_providers_native.action_execve *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f657865637665 : (unit) -> (Kernel_process_calls.process_call) =
        fun a0 -> Kernel_process_calls.Call_execve

      (* native kernel_syscall_providers_native.action_timer_create *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f74696d65725f637265617465 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (Uint63.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi) Soma_effect.table, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi, Uint63.t Soma_handles.reference, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, Uint63.t) Kernel_events.event_action) =
        fun a0 -> Kernel_events.sys_timer_create

      (* native kernel_syscall_providers_native.action_getcwd *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f676574637764 : (unit) -> ((float) Kernel_filesystem.filesystem_intrinsics -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Vfs.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (string, Vfs.node) Soma_effect.table, Tty.t, float, (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Vfs.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (string, Vfs.node) Soma_effect.table, Tty.t, float) Kernel_filesystem.filesystem_completion) Kernel_filesystem.filesystem_action) =
        fun a0 -> Kernel_filesystem.sys_getcwd

      (* native kernel_syscall_providers_native.action_getpid *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f676574706964 : (unit) -> (Kernel_process_calls.process_call) =
        fun a0 -> Kernel_process_calls.Call_getpid

      (* native kernel_syscall_providers_native.action_gettid *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f676574746964 : (unit) -> (Kernel_process_calls.process_call) =
        fun a0 -> Kernel_process_calls.Call_gettid

      (* native kernel_syscall_providers_native.borrow *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_626f72726f77 : 'a 'r. (unit) -> (('a, 'r) Soma_effect.callback -> 'a -> 'r) =
        fun a0 -> Fun.id

      (* native kernel_syscall_providers_native.action_openat *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f6f70656e6174 : (unit) -> ((float) Kernel_filesystem.filesystem_intrinsics -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Vfs.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (string, Vfs.node) Soma_effect.table, Tty.t, float, (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Vfs.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (string, Vfs.node) Soma_effect.table, Tty.t, float) Kernel_filesystem.filesystem_completion) Kernel_filesystem.filesystem_action) =
        fun a0 -> Kernel_filesystem.sys_openat

      (* native kernel_syscall_providers_native.action_sendto *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f73656e64746f : (unit) -> (Kernel_network.network_intrinsics -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Net.flow, Net.t, Uint63.t Soma_handles.promise, Soma_effect.text_buffer) Kernel_network.network_action) =
        fun a0 -> Kernel_network.sys_sendto

      (* native kernel_syscall_providers_native.action_setsid *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f736574736964 : (unit) -> (Kernel_process_calls.process_call) =
        fun a0 -> Kernel_process_calls.Call_setsid

      (* native kernel_syscall_providers_native.action_signal *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f7369676e616c : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> bool -> bool -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, unit -> unit) Kernel_signal_calls.action) =
        fun a0 -> Kernel_signal_calls.sys_signal

      (* native kernel_syscall_providers_native.action_sigprocmask *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f73696770726f636d61736b : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, unit -> unit) Kernel_signal_calls.action) =
        fun a0 -> Kernel_signal_calls.sys_sigprocmask

      (* native kernel_syscall_providers_native.action_socket *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f736f636b6574 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Net.flow, Net.t, Uint63.t Soma_handles.promise, Soma_effect.text_buffer) Kernel_network.network_action) =
        fun a0 -> Kernel_network.sys_socket

      (* native kernel_syscall_providers_native.action_statfs *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f737461746673 : (unit) -> (unit -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Vfs.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (string, Vfs.node) Soma_effect.table, Tty.t, float, (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Vfs.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (string, Vfs.node) Soma_effect.table, Tty.t, float) Kernel_filesystem.filesystem_completion) Kernel_filesystem.filesystem_action) =
        fun a0 -> Kernel_filesystem.sys_statfs

      (* native kernel_syscall_providers_native.action_close_range *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f636c6f73655f72616e6765 : (unit) -> ((Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.fd, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, Net.flow, Uint63.t) Kernel_descriptor.descriptor_action) =
        fun a0 -> Kernel_descriptor.close_range

      (* native kernel_syscall_providers_native.io_run *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_696f5f72756e : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.fd, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Vfs.node, (string * Vfs.node) Soma_effect.vector option Soma_handles.reference, (string * Vfs.node) Soma_effect.vector, (string, Vfs.node) Soma_effect.table, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_effect.text_buffer option Soma_handles.reference, Soma_effect.text_buffer, Bytes.t) Kernel_sysio.NativeBindings.effects -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.fd, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Vfs.node, (string * Vfs.node) Soma_effect.vector option Soma_handles.reference, (string * Vfs.node) Soma_effect.vector, (string, Vfs.node) Soma_effect.table, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_effect.text_buffer option Soma_handles.reference, Soma_effect.text_buffer, Bytes.t) Kernel_sysio.action -> Uint63.t Soma_handles.promise) =
        fun a0 -> Kernel_sysio.perform

      (* native kernel_syscall_providers_native.map_mmap *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_6d61705f6d6d6170 : (unit) -> (Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> (Vfs.node) Kernel_mapping.mapping_action) =
        fun a0 -> Kernel_mapping.mmap

      (* native kernel_syscall_providers_native.member *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_6d656d626572 : (unit) -> ((Uint63.t, unit) Soma_effect.table -> Uint63.t -> bool) =
        fun a0 -> Hashtbl.mem

      (* native kernel_syscall_providers_native.action_socketpair *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f736f636b657470616972 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Net.flow, Net.t, Uint63.t Soma_handles.promise, Soma_effect.text_buffer) Kernel_network.network_action) =
        fun a0 -> Kernel_network.sys_socketpair

      (* native kernel_syscall_providers_native.map_mremap *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_6d61705f6d72656d6170 : (unit) -> (Kernel_mapping.mapping_state -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> (Vfs.node) Kernel_mapping.mapping_action) =
        fun a0 -> Kernel_mapping.mremap

      (* native kernel_syscall_providers_native.map_munmap *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_6d61705f6d756e6d6170 : (unit) -> (((Uint63.t * Uint63.t) * Uint63.t) list -> Uint63.t -> Uint63.t -> (Vfs.node) Kernel_mapping.mapping_action) =
        fun a0 -> Kernel_mapping.munmap

      (* native kernel_syscall_providers_native.action_epoll_ctl *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f65706f6c6c5f63746c : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (Uint63.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi) Soma_effect.table, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi, Uint63.t Soma_handles.reference, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, Uint63.t) Kernel_events.event_action) =
        fun a0 -> Kernel_events.sys_epoll_ctl

      (* native kernel_syscall_providers_native.action_clock_nanosleep *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f636c6f636b5f6e616e6f736c656570 : (unit) -> (unit -> (float) Kernel_system.action) =
        fun a0 -> Kernel_system.clock_nanosleep

      (* native kernel_syscall_providers_native.syscall_flush *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_73797363616c6c5f666c757368 : (unit) -> ((unit -> unit) -> (unit -> Uint63.t Soma_handles.promise) -> Uint63.t Soma_handles.promise) =
        fun a0 -> Kernel_syscall_support.flush_with

      (* native kernel_syscall_providers_native.poll_run *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_706f6c6c5f72756e : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (Uint63.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi) Soma_effect.table, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi, Uint63.t Soma_handles.reference, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind) Kernel_events.NativeBindings.effects -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (Uint63.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi) Soma_effect.table, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi, Uint63.t Soma_handles.reference, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (Uint63.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi) Soma_effect.table, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi, Uint63.t Soma_handles.reference, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind) Kernel_events.event_program) Kernel_events.event_action -> Uint63.t Soma_handles.promise) =
        fun a0 -> Kernel_events.native_syscall

      (* native kernel_syscall_providers_native.action_dup *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f647570 : (unit) -> ((Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.fd, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, Net.flow, Uint63.t) Kernel_descriptor.descriptor_action) =
        fun a0 -> Kernel_descriptor.duplicate

      (* native kernel_syscall_providers_native.fold_shared *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_666f6c645f736861726564 : (unit) -> ((Uint63.t -> (Uint63.t * Uint63.t * Uint63.t) list -> ((Uint63.t * Uint63.t) * Uint63.t) list -> ((Uint63.t * Uint63.t) * Uint63.t) list) -> (Uint63.t, (Uint63.t * Uint63.t * Uint63.t) list) Soma_effect.table -> ((Uint63.t * Uint63.t) * Uint63.t) list -> ((Uint63.t * Uint63.t) * Uint63.t) list) =
        fun a0 -> Hashtbl.fold

      (* native kernel_syscall_providers_native.action_link_at *)
      let soma_native_6b65726e656c5f73797363616c6c5f70726f7669646572735f6e6174697665_616374696f6e5f6c696e6b5f6174 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Vfs.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (string, Vfs.node) Soma_effect.table, Tty.t, float, (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Vfs.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (string, Vfs.node) Soma_effect.table, Tty.t, float) Kernel_filesystem.filesystem_completion) Kernel_filesystem.filesystem_action) =
        fun a0 -> Kernel_filesystem.sys_link

      (* native kernel_routing_root_primitives.path_log *)
      let soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_706174685f6c6f67 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Uint63.t -> string -> unit) =
        fun a0 -> syscall_path_log

      (* native kernel_routing_root_primitives.system_config *)
      let soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_73797374656d5f636f6e666967 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> (Soma_nat.nat -> Uint63.t) -> (float) Kernel_system.operations) =
        fun a0 -> system_effects

      (* native kernel_routing_root_primitives.event_config *)
      let soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_6576656e745f636f6e666967 : (unit) -> (Soma_callable_97335ce7aabf279f4428be8e41d202953359399cfd4715122b3d7a956452c7aa.t) =
        fun a0 -> events_effects

      (* native kernel_routing_root_primitives.synchronize *)
      let soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_73796e6368726f6e697a65 : (unit) -> (unit -> unit) =
        fun a0 -> Guest.sync_icache

      (* native kernel_routing_root_primitives.unsupported_number *)
      let soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_756e737570706f727465645f6e756d626572 : (unit) -> (Uint63.t) =
        fun a0 -> enosys

      (* native kernel_routing_root_primitives.process_config *)
      let soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_70726f636573735f636f6e666967 : (unit) -> (Soma_callable_7d2c46207a927dad561e39eb00c079ab79dff500a07524d60304463f8b308123.t) =
        fun a0 -> process_call_effects

      (* native kernel_routing_root_primitives.capacity *)
      let soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_6361706163697479 : (unit) -> (Uint63.t) =
        fun a0 -> pipe_cap

      (* native kernel_routing_root_primitives.bad_descriptor *)
      let soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_6261645f64657363726970746f72 : (unit) -> (Uint63.t) =
        fun a0 -> ebadf

      (* native kernel_routing_root_primitives.mapping_config *)
      let soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_6d617070696e675f636f6e666967 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Vfs.node) Kernel_mapping.effects) =
        fun a0 -> mapping_effects

      (* native kernel_routing_root_primitives.maps *)
      let soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_6d617073 : (unit) -> ((Uint63.t, (Uint63.t * Uint63.t * Uint63.t) list) Soma_effect.table) =
        fun a0 -> shared_maps

      (* native kernel_routing_root_primitives.wait *)
      let soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_77616974 : (unit) -> (Soma_callable_a4361c0e8d885e53ad2c91878f293be63e4a961ac4adbb4e0ed70ecff02148a8.t) =
        fun a0 -> wait_until

      (* native kernel_routing_root_primitives.fd_config *)
      let soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_66645f636f6e666967 : (unit) -> (Soma_callable_bdff5029ba525e9f67c0e4f446260ef071e0f0509bc5137aeb2d3ec7b9d1fb11.t) =
        fun a0 -> fd_effects

      (* native kernel_routing_root_primitives.registers *)
      let soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_726567697374657273 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Soma_nat.nat -> Uint63.t) =
        fun a0 -> reg

      (* native kernel_routing_root_primitives.clone *)
      let soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_636c6f6e65 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t Soma_handles.promise) =
        fun a0 -> do_clone

      (* native kernel_routing_root_primitives.close *)
      let soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_636c6f7365 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> Uint63.t) =
        fun a0 -> close_fd

      (* native kernel_routing_root_primitives.files *)
      let soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_66696c6573 : (unit) -> ((float) Kernel_filesystem.filesystem_intrinsics) =
        fun a0 -> filesystem_native

      (* native kernel_routing_root_primitives.futex *)
      let soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_6675746578 : (unit) -> ((Soma_nat.nat -> Uint63.t) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u) Kernel_wait.futex_operations) =
        fun a0 -> futex_effects

      (* native kernel_routing_root_primitives.file_config *)
      let soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_66696c655f636f6e666967 : (unit) -> ((Soma_nat.nat -> Uint63.t) -> (Soma_nat.nat -> string) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Vfs.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (string, Vfs.node) Soma_effect.table, Tty.t, float) Kernel_filesystem.NativeBindings.effects) =
        fun a0 -> filesystem_configure

      (* native kernel_routing_root_primitives.network *)
      let soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_6e6574776f726b : (unit) -> (Kernel_network.network_intrinsics) =
        fun a0 -> network_native

      (* native kernel_routing_root_primitives.assemble *)
      let soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_617373656d626c65 : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Soma_nat.nat -> Uint63.t) -> (Uint63.t -> Uint63.t Soma_handles.promise) -> bool Soma_handles.reference -> Soma_callable_5f5623b40863893eccb9f748757fdf89922823cc6d7dd475ed44d479697dcb86.t -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Uint63.t -> string -> unit) -> (float) Kernel_filesystem.filesystem_intrinsics -> ((Soma_nat.nat -> Uint63.t) -> (Soma_nat.nat -> string) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Vfs.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (string, Vfs.node) Soma_effect.table, Tty.t, float) Kernel_filesystem.NativeBindings.effects) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Vfs.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (string, Vfs.node) Soma_effect.table, Tty.t, float, string) Kernel_filesystem.filesystem_action -> string) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> (Soma_nat.nat -> Uint63.t) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.fd, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Vfs.node, (string * Vfs.node) Soma_effect.vector option Soma_handles.reference, (string * Vfs.node) Soma_effect.vector, (string, Vfs.node) Soma_effect.table, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_effect.text_buffer option Soma_handles.reference, Soma_effect.text_buffer, Bytes.t) Kernel_sysio.NativeBindings.effects) -> Soma_callable_bdff5029ba525e9f67c0e4f446260ef071e0f0509bc5137aeb2d3ec7b9d1fb11.t -> Soma_callable_97335ce7aabf279f4428be8e41d202953359399cfd4715122b3d7a956452c7aa.t -> Soma_callable_a4361c0e8d885e53ad2c91878f293be63e4a961ac4adbb4e0ed70ecff02148a8.t -> Soma_callable_7d2c46207a927dad561e39eb00c079ab79dff500a07524d60304463f8b308123.t -> ((Soma_nat.nat -> Uint63.t) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, unit -> unit) Kernel_signal_calls.effects) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> (Soma_nat.nat -> Uint63.t) -> (float) Kernel_system.operations) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> (Soma_nat.nat -> Uint63.t) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Net.flow, Net.t, Soma_effect.text_buffer) Kernel_network.NativeBindings.effects) -> Kernel_network.network_intrinsics -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> (Vfs.node) Kernel_mapping.effects) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Kernel_mapping.mapping_state) -> (Uint63.t, (Uint63.t * Uint63.t * Uint63.t) list) Soma_effect.table -> (Uint63.t -> ((Uint63.t * Uint63.t) * Uint63.t) list) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> Uint63.t) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.fd option) -> Uint63.t -> Uint63.t -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t Soma_handles.promise) -> ((Soma_nat.nat -> Uint63.t) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u) Kernel_wait.futex_operations) -> (unit -> unit) -> (Uint63.t, unit) Soma_effect.table -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> unit) -> Uint63.t -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Uint63.t Soma_handles.promise, (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Vfs.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (string, Vfs.node) Soma_effect.table, Tty.t, float, (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Vfs.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (string, Vfs.node) Soma_effect.table, Tty.t, float) Kernel_filesystem.filesystem_completion) Kernel_filesystem.filesystem_action, (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.fd, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Vfs.node, (string * Vfs.node) Soma_effect.vector option Soma_handles.reference, (string * Vfs.node) Soma_effect.vector, (string, Vfs.node) Soma_effect.table, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_effect.text_buffer option Soma_handles.reference, Soma_effect.text_buffer, Bytes.t) Kernel_sysio.action, (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.fd, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, Net.flow, Uint63.t) Kernel_descriptor.descriptor_action, (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (Uint63.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi) Soma_effect.table, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi, Uint63.t Soma_handles.reference, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, Uint63.t) Kernel_events.event_action, (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (Uint63.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi) Soma_effect.table, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi, Uint63.t Soma_handles.reference, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (Uint63.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi) Soma_effect.table, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi, Uint63.t Soma_handles.reference, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind) Kernel_events.event_program) Kernel_events.event_action, Kernel_process_calls.process_call, (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, unit -> unit) Kernel_signal_calls.action, (float) Kernel_system.action, (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Net.flow, Net.t, Uint63.t Soma_handles.promise, Soma_effect.text_buffer) Kernel_network.network_action, (Vfs.node) Kernel_mapping.mapping_action, Kernel_mapping.mapping_state) Kernel_syscall_dispatch.routes) =
        fun a0 -> Kernel_syscall_providers.assemble

      (* native kernel_routing_root_primitives.mapping_state *)
      let soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_6d617070696e675f7374617465 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Kernel_mapping.mapping_state) =
        fun a0 -> mapping_state

      (* native kernel_routing_root_primitives.dispatch *)
      let soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_6469737061746368 : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Uint63.t Soma_handles.promise, (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Vfs.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (string, Vfs.node) Soma_effect.table, Tty.t, float, (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Vfs.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (string, Vfs.node) Soma_effect.table, Tty.t, float) Kernel_filesystem.filesystem_completion) Kernel_filesystem.filesystem_action, (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.fd, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Vfs.node, (string * Vfs.node) Soma_effect.vector option Soma_handles.reference, (string * Vfs.node) Soma_effect.vector, (string, Vfs.node) Soma_effect.table, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_effect.text_buffer option Soma_handles.reference, Soma_effect.text_buffer, Bytes.t) Kernel_sysio.action, (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.fd, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, Net.flow, Uint63.t) Kernel_descriptor.descriptor_action, (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (Uint63.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi) Soma_effect.table, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi, Uint63.t Soma_handles.reference, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, Uint63.t) Kernel_events.event_action, (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (Uint63.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi) Soma_effect.table, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi, Uint63.t Soma_handles.reference, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind, (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (Uint63.t, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi) Soma_effect.table, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi, Uint63.t Soma_handles.reference, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind) Kernel_events.event_program) Kernel_events.event_action, Kernel_process_calls.process_call, (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, unit -> unit) Kernel_signal_calls.action, (float) Kernel_system.action, (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Net.flow, Net.t, Uint63.t Soma_handles.promise, Soma_effect.text_buffer) Kernel_network.network_action, (Vfs.node) Kernel_mapping.mapping_action, Kernel_mapping.mapping_state) Kernel_syscall_dispatch.routes -> (Uint63.t -> (Soma_nat.nat -> Uint63.t) -> Uint63.t -> Kernel_syscall.syscall_kind) -> Uint63.t -> Uint63.t -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Uint63.t -> Uint63.t Soma_handles.promise) =
        fun a0 -> Kernel_syscall_dispatch.dispatch_with

      (* native kernel_routing_root_primitives.high_base *)
      let soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_686967685f62617365 : (unit) -> (Uint63.t) =
        fun a0 -> Guest.high_base

      (* native kernel_routing_root_primitives.network_config *)
      let soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_6e6574776f726b5f636f6e666967 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> (Soma_nat.nat -> Uint63.t) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Net.flow, Net.t, Soma_effect.text_buffer) Kernel_network.NativeBindings.effects) =
        fun a0 -> network_effects

      (* native kernel_routing_root_primitives.ranges *)
      let soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_72616e676573 : (unit) -> (Uint63.t -> ((Uint63.t * Uint63.t) * Uint63.t) list) =
        fun a0 -> shared_ranges

      (* native kernel_routing_root_primitives.tracing *)
      let soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_74726163696e67 : (unit) -> (bool Soma_handles.reference) =
        fun a0 -> trace

      (* native kernel_routing_root_primitives.classify *)
      let soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_636c617373696679 : (unit) -> (Uint63.t -> (Soma_nat.nat -> Uint63.t) -> Uint63.t -> Kernel_syscall.syscall_kind) =
        fun a0 -> Dispatch.classify

      (* native kernel_routing_root_primitives.high_top *)
      let soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_686967685f746f70 : (unit) -> (Uint63.t) =
        fun a0 -> Guest.high_top

      (* native kernel_routing_root_primitives.signal_config *)
      let soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_7369676e616c5f636f6e666967 : (unit) -> ((Soma_nat.nat -> Uint63.t) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, unit -> unit) Kernel_signal_calls.effects) =
        fun a0 -> signal_call_effects

      (* native kernel_routing_root_primitives.file_perform *)
      let soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_66696c655f706572666f726d : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Vfs.node, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, (string, Vfs.node) Soma_effect.table, Tty.t, float, string) Kernel_filesystem.filesystem_action -> string) =
        fun a0 -> filesystem_perform

      (* native kernel_routing_root_primitives.unsupported_log *)
      let soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_756e737570706f727465645f6c6f67 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> unit) =
        fun a0 -> syscall_unsupported_log

      (* native kernel_routing_root_primitives.unsupported *)
      let soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_756e737570706f72746564 : (unit) -> ((Uint63.t, unit) Soma_effect.table) =
        fun a0 -> nsys

      (* native kernel_routing_root_primitives.descriptor *)
      let soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_64657363726970746f72 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.fd option) =
        fun a0 -> get_fd

      (* native kernel_routing_root_primitives.returned *)
      let soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_72657475726e6564 : (unit) -> (Uint63.t -> Uint63.t Soma_handles.promise) =
        fun a0 -> ret

      (* native kernel_routing_root_primitives.io_config *)
      let soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_696f5f636f6e666967 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> (Soma_nat.nat -> Uint63.t) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.fd, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj, Vfs.node, (string * Vfs.node) Soma_effect.vector option Soma_handles.reference, (string * Vfs.node) Soma_effect.vector, (string, Vfs.node) Soma_effect.table, Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe, Soma_effect.text_buffer option Soma_handles.reference, Soma_effect.text_buffer, Bytes.t) Kernel_sysio.NativeBindings.effects) =
        fun a0 -> sysio_effects

      (* native kernel_routing_root_primitives.cstring *)
      let soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_63737472696e67 : (unit) -> (Soma_callable_5f5623b40863893eccb9f748757fdf89922823cc6d7dd475ed44d479697dcb86.t) =
        fun a0 -> Guest.cstring

      (* native kernel_proc_layout_native.read_process_state *)
      let soma_native_6b65726e656c5f70726f635f6c61796f75745f6e6174697665_726561645f70726f636573735f7374617465 : (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> a0.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.process_state

      (* native kernel_proc_layout_native.read_owned_span *)
      let soma_native_6b65726e656c5f70726f635f6c61796f75745f6e6174697665_726561645f6f776e65645f7370616e : (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) -> (((Uint63.t * Uint63.t) * Uint63.t) option) =
        fun a0 -> a0.Kernel_process.proc_owned_space

      (* native kernel_objects_native.null_object *)
      let soma_native_6b65726e656c5f6f626a656374735f6e6174697665_6e756c6c5f6f626a656374 : (unit) -> (Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind) =
        fun a0 -> Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.Null

      (* native kernel_socket_runtime_native.memset *)
      let soma_native_6b65726e656c5f736f636b65745f72756e74696d655f6e6174697665_6d656d736574 : (unit) -> (Uint63.t -> Uint63.t -> Soma_nat.nat -> unit) =
        fun a0 -> Guest.memset

      (* native kernel_socket_runtime_native.label_socket *)
      let soma_native_6b65726e656c5f736f636b65745f72756e74696d655f6e6174697665_6c6162656c5f736f636b6574 : 'a. (((string -> Uint63.t option) option, ((unit -> unit) option, (('a) Kernel_socket.socket_action, 'a) Soma_effect.callback) Soma_effect.callback) Soma_effect.callback) -> (('a) Soma_callable_f31aefb71ca521fa901e6742cd24c1e5b8b8d1acfcdef5342e8581481877dbae.t) =
        fun a0 -> (fun ?parse:value0 -> let tail0 = a0 value0 in (fun ?clear_error:value1 -> let tail1 = tail0 value1 in tail1))

      (* native kernel_socket_runtime_native.parse_native *)
      let soma_native_6b65726e656c5f736f636b65745f72756e74696d655f6e6174697665_70617273655f6e6174697665 : (unit) -> (string -> Uint63.t option) =
        fun a0 -> Stdlib.int_of_string_opt

      (* native kernel_socket_runtime_native.failwith *)
      let soma_native_6b65726e656c5f736f636b65745f72756e74696d655f6e6174697665_6661696c77697468 : 'a. (unit) -> (string -> 'a) =
        fun a0 -> Stdlib.failwith

      (* native kernel_socket_runtime_native.peek *)
      let soma_native_6b65726e656c5f736f636b65745f72756e74696d655f6e6174697665_7065656b : (unit) -> (Uint63.t -> Soma_nat.nat -> string) =
        fun a0 -> Guest.peek

      (* native kernel_socket_runtime_native.poke *)
      let soma_native_6b65726e656c5f736f636b65745f72756e74696d655f6e6174697665_706f6b65 : (unit) -> (Uint63.t -> string -> unit) =
        fun a0 -> Guest.poke

      (* native kernel_socket_runtime_native.get32 *)
      let soma_native_6b65726e656c5f736f636b65745f72756e74696d655f6e6174697665_6765743332 : (unit) -> (Uint63.t -> Uint63.t) =
        fun a0 -> Guest.get_u32

      (* native kernel_socket_runtime_native.set16 *)
      let soma_native_6b65726e656c5f736f636b65745f72756e74696d655f6e6174697665_7365743136 : (unit) -> (Uint63.t -> Uint63.t -> unit) =
        fun a0 -> Guest.set_u16

      (* native kernel_socket_runtime_native.set32 *)
      let soma_native_6b65726e656c5f736f636b65745f72756e74696d655f6e6174697665_7365743332 : (unit) -> (Uint63.t -> Uint63.t -> unit) =
        fun a0 -> Guest.set_u32

      (* native kernel_socket_runtime_native.assemble *)
      let soma_native_6b65726e656c5f736f636b65745f72756e74696d655f6e6174697665_617373656d626c65 : 'a. (unit) -> ((Uint63.t -> Uint63.t) -> (Uint63.t -> Soma_nat.nat -> string) -> (Uint63.t -> Uint63.t -> Soma_nat.nat -> unit) -> (Uint63.t -> Uint63.t -> unit) -> (Uint63.t -> Uint63.t -> unit) -> (Uint63.t -> string -> unit) -> (string -> 'a) -> (string -> 'a) -> (string -> Uint63.t option) -> (string -> Uint63.t option) option -> (unit -> unit) option -> ('a) Kernel_socket.socket_action -> 'a) =
        fun a0 -> Kernel_socket.assemble

      (* native kernel_socket_runtime_native.invalid_arg *)
      let soma_native_6b65726e656c5f736f636b65745f72756e74696d655f6e6174697665_696e76616c69645f617267 : 'a. (unit) -> (string -> 'a) =
        fun a0 -> Stdlib.invalid_arg

      (* native kernel_socket_runtime_native.as_callback *)
      let soma_native_6b65726e656c5f736f636b65745f72756e74696d655f6e6174697665_61735f63616c6c6261636b : 'a. (unit) -> (((string -> Uint63.t option) option -> (unit -> unit) option -> ('a) Kernel_socket.socket_action -> 'a) -> ((string -> Uint63.t option) option, ((unit -> unit) option, (('a) Kernel_socket.socket_action, 'a) Soma_effect.callback) Soma_effect.callback) Soma_effect.callback) =
        fun a0 -> Fun.id

      (* native kernel_envelope_inspect.inspect_descriptor *)
      let soma_native_6b65726e656c5f656e76656c6f70655f696e7370656374_696e73706563745f64657363726970746f72 : 'd 's 'a. ((('d, 's, 'a) Soma_callable_69abf2f934d7265d19d3b40593a1adfe9e518131d6cc8cd182c1edf1a593b1e8.t) * (('d) * ((Uint63.t -> 'a) * (('s -> 'a) * (unit -> 'a))))) -> ('a) =
        fun (a0, (a1, (a2, (a3, a4)))) -> a0 a1 ~pair:a2 ~internet:a3 ~other:a4

    end
    (* Generated from soma/kernel_routing_root.soma and its checked .exp; do not edit. *)

    type __ = Obj.t


    let __soma_brand_unit0 = object end


    let __soma_brand_bool = object end


    let __soma_brand_nat = object end


    let __soma_brand_option = object end


    let __soma_brand_prod = object end


    let __soma_brand_list = object end


    let __soma_brand_promise = object end


    let __soma_brand_deferred = object end


    let __soma_brand_reference = object end


    let __soma_brand_exception_value = object end


    let __soma_brand_ascii = object end


    let __soma_brand_string = object end


    let __soma_brand_callback = object end


    let __soma_brand_vector = object end


    let __soma_brand_text_buffer = object end


    let __soma_brand_table = object end


    let __soma_brand_triple = object end


    let __soma_brand_progress = object end


    let __soma_brand_program = object end
    let __soma_brand_entry = object end


    let __soma_brand_routes = object end

    type file_node = Vfs.node

    type terminal = Tty.t

    type flow = Net.flow

    type pipe =
      Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.pipe

    type obj =
      Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.obj

    type okind =
      Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.okind

    type sock =
      Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.sock

    type epi =
      Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.epi

    type fd =
      Soma_algebraic_fc32c35380214c3f78f7b4fe3a3e321f7de42a60f7cf3d9b682684a0d2af371e.fd

    type 't wakeup = 't Lwt.u

    type proc =
      Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc

    type thread =
      Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread

    type guest_cstring =
      Soma_callable_5f5623b40863893eccb9f748757fdf89922823cc6d7dd475ed44d479697dcb86.t

    type seconds = float

    type bytes = Bytes.t

    type stack = Net.t

    type 'f file_native = 'f Kernel_filesystem.filesystem_intrinsics

    type network_native = Kernel_network.network_intrinsics

    type ('p, 't, 'n, 'o, 'd, 'h, 'f) file_completion =
      ('p, 't, 'n, 'o, 'd, 'h, 'f) Kernel_filesystem.filesystem_completion

    type ('p, 't, 'n, 'o, 'd, 'h, 'f, 'a) file_plan =
      ('p, 't, 'n, 'o, 'd, 'h, 'f, 'a) Kernel_filesystem.filesystem_action

    type ('p, 'd, 'o, 'n, 's, 'c, 'h, 'q, 'v, 'b, 'x) io_plan =
      ('p, 'd, 'o, 'n, 's, 'c, 'h, 'q, 'v, 'b, 'x) Kernel_sysio.action

    type ('d, 'o, 'p, 's, 'f, 'a) fd_plan =
      ('d, 'o, 'p, 's, 'f, 'a) Kernel_descriptor.descriptor_action

    type ('p, 'o, 'h, 'e, 'c, 'm, 'a) event_plan =
      ('p, 'o, 'h, 'e, 'c, 'm, 'a) Kernel_events.event_action

    type ('p, 'o, 'h, 'e, 'c, 'm) event_program =
      ('p, 'o, 'h, 'e, 'c, 'm) Kernel_events.event_program

    type process_call = Kernel_process_calls.process_call

    type ('p, 't, 'i) signal_plan = ('p, 't, 'i) Kernel_signal_calls.action

    type 'f system_plan = 'f Kernel_system.action

    type ('p, 'o, 'k, 'b, 'f, 'n, 'q, 's) network_plan =
      ('p, 'o, 'k, 'b, 'f, 'n, 'q, 's) Kernel_network.network_action

    type 'n mapping_plan = 'n Kernel_mapping.mapping_action

    type map_state = Kernel_mapping.mapping_state

    type ('p, 't, 'n, 'o, 'd, 'h, 'f) file_effects =
      ('p, 't, 'n, 'o, 'd, 'h, 'f) Kernel_filesystem.NativeBindings.effects

    type ('p, 'd, 'o, 'n, 's, 'c, 'h, 'q, 'v, 'b, 'x) io_effects =
      ('p, 'd, 'o, 'n, 's, 'c, 'h, 'q, 'v, 'b, 'x) Kernel_sysio.NativeBindings.effects

    type ('p, 't, 'i) signal_effects = ('p, 't, 'i) Kernel_signal_calls.effects

    type 'f system_effects = 'f Kernel_system.operations

    type ('p, 'o, 'k, 'b, 'f, 'n, 's) network_effects =
      ('p, 'o, 'k, 'b, 'f, 'n, 's) Kernel_network.NativeBindings.effects

    type 'n mapping_effects = 'n Kernel_mapping.effects

    type ('t, 'w) futex_effects = ('t, 'w) Kernel_wait.futex_operations

    type fd_factory =
      Soma_callable_bdff5029ba525e9f67c0e4f446260ef071e0f0509bc5137aeb2d3ec7b9d1fb11.t

    type event_factory =
      Soma_callable_97335ce7aabf279f4428be8e41d202953359399cfd4715122b3d7a956452c7aa.t

    type wait_factory =
      Soma_callable_a4361c0e8d885e53ad2c91878f293be63e4a961ac4adbb4e0ed70ecff02148a8.t

    type process_factory =
      Soma_callable_7d2c46207a927dad561e39eb00c079ab79dff500a07524d60304463f8b308123.t

    type kind =
      Soma_enum_854a6f3355eaf7c1366a33c094086aaa4c0dbdfd1126645189b5aacf0852936b.t

    type assembly_signature =
      (thread -> int -> Uint63.t) -> (Uint63.t -> Uint63.t Soma_handles.promise)
      -> bool Soma_handles.reference -> guest_cstring -> (proc -> thread ->
      Uint63.t -> string -> unit) -> seconds file_native -> ((int -> Uint63.t) ->
      (int -> string) -> (proc, thread, file_node, obj, (string, file_node)
      Soma_effect.table, terminal, seconds) file_effects) -> ((proc, thread,
      file_node, obj, (string, file_node) Soma_effect.table, terminal, seconds,
      string) file_plan -> string) -> (thread -> (int -> Uint63.t) -> (proc, fd,
      obj, file_node, (string * file_node) Soma_effect.vector option
      Soma_handles.reference, (string * file_node) Soma_effect.vector, (string,
      file_node) Soma_effect.table, pipe, Soma_effect.text_buffer option
      Soma_handles.reference, Soma_effect.text_buffer, bytes) io_effects) ->
      fd_factory -> event_factory -> wait_factory -> process_factory -> ((int ->
      Uint63.t) -> (proc, thread, unit -> unit) signal_effects) -> (thread ->
      (int -> Uint63.t) -> seconds system_effects) -> (thread -> (int ->
      Uint63.t) -> (proc, obj, sock, pipe, flow, stack, Soma_effect.text_buffer)
      network_effects) -> network_native -> (proc -> file_node mapping_effects)
      -> (proc -> map_state) -> (Uint63.t, (Uint63.t, Uint63.t, Uint63.t)
      Soma_effect.triple list) Soma_effect.table -> (Uint63.t ->
      ((Uint63.t * Uint63.t) * Uint63.t) list) -> (proc -> Uint63.t -> Uint63.t)
      -> (proc -> Uint63.t -> fd option) -> Uint63.t -> Uint63.t -> (thread ->
      Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t
      Soma_handles.promise) -> ((int -> Uint63.t) -> (thread, unit wakeup)
      futex_effects) -> (unit -> unit) -> (Uint63.t, unit) Soma_effect.table ->
      (proc -> Uint63.t -> unit) -> Uint63.t -> (proc, thread, Uint63.t
      Soma_handles.promise, (proc, thread, file_node, obj, (string, file_node)
      Soma_effect.table, terminal, seconds, (proc, thread, file_node, obj,
      (string, file_node) Soma_effect.table, terminal, seconds) file_completion)
      file_plan, (proc, fd, obj, file_node, (string * file_node)
      Soma_effect.vector option Soma_handles.reference, (string * file_node)
      Soma_effect.vector, (string, file_node) Soma_effect.table, pipe,
      Soma_effect.text_buffer option Soma_handles.reference,
      Soma_effect.text_buffer, bytes) io_plan, (fd, obj, pipe, sock, flow,
      Uint63.t) fd_plan, (proc, obj, (Uint63.t, epi) Soma_effect.table, epi,
      Uint63.t Soma_handles.reference, okind, Uint63.t) event_plan, (proc, obj,
      (Uint63.t, epi) Soma_effect.table, epi, Uint63.t Soma_handles.reference,
      okind, (proc, obj, (Uint63.t, epi) Soma_effect.table, epi, Uint63.t
      Soma_handles.reference, okind) event_program) event_plan, process_call,
      (proc, thread, unit -> unit) signal_plan, seconds system_plan, (proc, obj,
      sock, pipe, flow, stack, Uint63.t Soma_handles.promise,
      Soma_effect.text_buffer) network_plan, file_node mapping_plan, map_state)
      Soma_record_e967083c6d070c01d75880fee1e0c4680b960375322353ec8d61331cb1f7f24d.t

    type route_type =
      (proc, thread, Uint63.t Soma_handles.promise, (proc, thread, file_node,
      obj, (string, file_node) Soma_effect.table, terminal, seconds, (proc,
      thread, file_node, obj, (string, file_node) Soma_effect.table, terminal,
      seconds) file_completion) file_plan, (proc, fd, obj, file_node,
      (string * file_node) Soma_effect.vector option Soma_handles.reference,
      (string * file_node) Soma_effect.vector, (string, file_node)
      Soma_effect.table, pipe, Soma_effect.text_buffer option
      Soma_handles.reference, Soma_effect.text_buffer, bytes) io_plan, (fd, obj,
      pipe, sock, flow, Uint63.t) fd_plan, (proc, obj, (Uint63.t, epi)
      Soma_effect.table, epi, Uint63.t Soma_handles.reference, okind, Uint63.t)
      event_plan, (proc, obj, (Uint63.t, epi) Soma_effect.table, epi, Uint63.t
      Soma_handles.reference, okind, (proc, obj, (Uint63.t, epi)
      Soma_effect.table, epi, Uint63.t Soma_handles.reference, okind)
      event_program) event_plan, process_call, (proc, thread, unit -> unit)
      signal_plan, seconds system_plan, (proc, obj, sock, pipe, flow, stack,
      Uint63.t Soma_handles.promise, Soma_effect.text_buffer) network_plan,
      file_node mapping_plan, map_state)
      Soma_record_e967083c6d070c01d75880fee1e0c4680b960375322353ec8d61331cb1f7f24d.t

    (** val assemble : (unit, assembly_signature) Soma_effect.callback **)

    let assemble = Kernel_routing_root_bindings.soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_617373656d626c65

    type registers_type = thread -> int -> Uint63.t

    (** val registers : (unit, registers_type) Soma_effect.callback **)

    let registers = Kernel_routing_root_bindings.soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_726567697374657273

    type returned_type = Uint63.t -> Uint63.t Soma_handles.promise

    (** val returned : (unit, returned_type) Soma_effect.callback **)

    let returned = Kernel_routing_root_bindings.soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_72657475726e6564

    type tracing_type = bool Soma_handles.reference

    (** val tracing : (unit, tracing_type) Soma_effect.callback **)

    let tracing = Kernel_routing_root_bindings.soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_74726163696e67

    type cstring_type = guest_cstring

    (** val cstring : (unit, cstring_type) Soma_effect.callback **)

    let cstring = Kernel_routing_root_bindings.soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_63737472696e67

    type path_log_type = proc -> thread -> Uint63.t -> string -> unit

    (** val path_log : (unit, path_log_type) Soma_effect.callback **)

    let path_log = Kernel_routing_root_bindings.soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_706174685f6c6f67

    type files_type = seconds file_native

    (** val files : (unit, files_type) Soma_effect.callback **)

    let files = Kernel_routing_root_bindings.soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_66696c6573

    type file_config_type =
      (int -> Uint63.t) -> (int -> string) -> (proc, thread, file_node, obj,
      (string, file_node) Soma_effect.table, terminal, seconds) file_effects

    (** val file_config : (unit, file_config_type) Soma_effect.callback **)

    let file_config = Kernel_routing_root_bindings.soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_66696c655f636f6e666967

    type file_perform_type =
      (proc, thread, file_node, obj, (string, file_node) Soma_effect.table,
      terminal, seconds, string) file_plan -> string

    (** val file_perform : (unit, file_perform_type) Soma_effect.callback **)

    let file_perform = Kernel_routing_root_bindings.soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_66696c655f706572666f726d

    type io_config_type =
      thread -> (int -> Uint63.t) -> (proc, fd, obj, file_node,
      (string * file_node) Soma_effect.vector option Soma_handles.reference,
      (string * file_node) Soma_effect.vector, (string, file_node)
      Soma_effect.table, pipe, Soma_effect.text_buffer option
      Soma_handles.reference, Soma_effect.text_buffer, bytes) io_effects

    (** val io_config : (unit, io_config_type) Soma_effect.callback **)

    let io_config = Kernel_routing_root_bindings.soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_696f5f636f6e666967

    type fd_config_type = fd_factory

    (** val fd_config : (unit, fd_config_type) Soma_effect.callback **)

    let fd_config = Kernel_routing_root_bindings.soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_66645f636f6e666967

    type event_config_type = event_factory

    (** val event_config : (unit, event_config_type) Soma_effect.callback **)

    let event_config = Kernel_routing_root_bindings.soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_6576656e745f636f6e666967

    type wait_type = wait_factory

    (** val wait : (unit, wait_type) Soma_effect.callback **)

    let wait = Kernel_routing_root_bindings.soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_77616974

    type process_config_type = process_factory

    (** val process_config : (unit, process_config_type) Soma_effect.callback **)

    let process_config = Kernel_routing_root_bindings.soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_70726f636573735f636f6e666967

    type signal_config_type =
      (int -> Uint63.t) -> (proc, thread, unit -> unit) signal_effects

    (** val signal_config : (unit, signal_config_type) Soma_effect.callback **)

    let signal_config = Kernel_routing_root_bindings.soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_7369676e616c5f636f6e666967

    type system_config_type =
      thread -> (int -> Uint63.t) -> seconds system_effects

    (** val system_config : (unit, system_config_type) Soma_effect.callback **)

    let system_config = Kernel_routing_root_bindings.soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_73797374656d5f636f6e666967

    type network_config_type =
      thread -> (int -> Uint63.t) -> (proc, obj, sock, pipe, flow, stack,
      Soma_effect.text_buffer) network_effects

    (** val network_config : (unit, network_config_type) Soma_effect.callback **)

    let network_config = Kernel_routing_root_bindings.soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_6e6574776f726b5f636f6e666967

    type network_type = network_native

    (** val network : (unit, network_type) Soma_effect.callback **)

    let network = Kernel_routing_root_bindings.soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_6e6574776f726b

    type mapping_config_type = proc -> file_node mapping_effects

    (** val mapping_config : (unit, mapping_config_type) Soma_effect.callback **)

    let mapping_config = Kernel_routing_root_bindings.soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_6d617070696e675f636f6e666967

    type mapping_state_type = proc -> map_state

    (** val mapping_state : (unit, mapping_state_type) Soma_effect.callback **)

    let mapping_state = Kernel_routing_root_bindings.soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_6d617070696e675f7374617465

    type maps_type =
      (Uint63.t, (Uint63.t, Uint63.t, Uint63.t) Soma_effect.triple list)
      Soma_effect.table

    (** val maps : (unit, maps_type) Soma_effect.callback **)

    let maps = Kernel_routing_root_bindings.soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_6d617073

    type ranges_type = Uint63.t -> ((Uint63.t * Uint63.t) * Uint63.t) list

    (** val ranges : (unit, ranges_type) Soma_effect.callback **)

    let ranges = Kernel_routing_root_bindings.soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_72616e676573

    type close_type = proc -> Uint63.t -> Uint63.t

    (** val close : (unit, close_type) Soma_effect.callback **)

    let close = Kernel_routing_root_bindings.soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_636c6f7365

    type descriptor_type = proc -> Uint63.t -> fd option

    (** val descriptor : (unit, descriptor_type) Soma_effect.callback **)

    let descriptor = Kernel_routing_root_bindings.soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_64657363726970746f72

    type capacity_type = Uint63.t

    (** val capacity : (unit, capacity_type) Soma_effect.callback **)

    let capacity = Kernel_routing_root_bindings.soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_6361706163697479

    type bad_descriptor_type = Uint63.t

    (** val bad_descriptor : (unit, bad_descriptor_type) Soma_effect.callback **)

    let bad_descriptor = Kernel_routing_root_bindings.soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_6261645f64657363726970746f72

    type clone_type =
      thread -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t ->
      Uint63.t Soma_handles.promise

    (** val clone : (unit, clone_type) Soma_effect.callback **)

    let clone = Kernel_routing_root_bindings.soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_636c6f6e65

    type futex_type = (int -> Uint63.t) -> (thread, unit wakeup) futex_effects

    (** val futex : (unit, futex_type) Soma_effect.callback **)

    let futex = Kernel_routing_root_bindings.soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_6675746578

    type synchronize_type = unit -> unit

    (** val synchronize : (unit, synchronize_type) Soma_effect.callback **)

    let synchronize = Kernel_routing_root_bindings.soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_73796e6368726f6e697a65

    type unsupported_type = (Uint63.t, unit) Soma_effect.table

    (** val unsupported : (unit, unsupported_type) Soma_effect.callback **)

    let unsupported = Kernel_routing_root_bindings.soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_756e737570706f72746564

    type unsupported_log_type = proc -> Uint63.t -> unit

    (** val unsupported_log :
        (unit, unsupported_log_type) Soma_effect.callback **)

    let unsupported_log = Kernel_routing_root_bindings.soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_756e737570706f727465645f6c6f67

    type unsupported_number_type = Uint63.t

    (** val unsupported_number :
        (unit, unsupported_number_type) Soma_effect.callback **)

    let unsupported_number = Kernel_routing_root_bindings.soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_756e737570706f727465645f6e756d626572

    (** val classify :
        (unit, Uint63.t -> (int -> Uint63.t) -> Uint63.t -> kind)
        Soma_effect.callback **)

    let classify = Kernel_routing_root_bindings.soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_636c617373696679

    (** val high_base : (unit, Uint63.t) Soma_effect.callback **)

    let high_base = Kernel_routing_root_bindings.soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_686967685f62617365

    (** val high_top : (unit, Uint63.t) Soma_effect.callback **)

    let high_top = Kernel_routing_root_bindings.soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_686967685f746f70

    (** val dispatch :
        (unit, route_type -> (Uint63.t -> (int -> Uint63.t) -> Uint63.t -> kind)
        -> Uint63.t -> Uint63.t -> thread -> Uint63.t -> Uint63.t
        Soma_handles.promise) Soma_effect.callback **)

    let dispatch = Kernel_routing_root_bindings.soma_native_6b65726e656c5f726f7574696e675f726f6f745f7072696d697469766573_6469737061746368

    (** val body :
        ((proc, thread, Uint63.t Soma_handles.promise, (proc, thread, file_node,
        obj, (string, file_node) Soma_effect.table, terminal, seconds, (proc,
        thread, file_node, obj, (string, file_node) Soma_effect.table, terminal,
        seconds) file_completion) file_plan, (proc, fd, obj, file_node,
        (string * file_node) Soma_effect.vector option Soma_handles.reference,
        (string * file_node) Soma_effect.vector, (string, file_node)
        Soma_effect.table, pipe, Soma_effect.text_buffer option
        Soma_handles.reference, Soma_effect.text_buffer, bytes) io_plan, (fd,
        obj, pipe, sock, flow, Uint63.t) fd_plan, (proc, obj, (Uint63.t, epi)
        Soma_effect.table, epi, Uint63.t Soma_handles.reference, okind, Uint63.t)
        event_plan, (proc, obj, (Uint63.t, epi) Soma_effect.table, epi, Uint63.t
        Soma_handles.reference, okind, (proc, obj, (Uint63.t, epi)
        Soma_effect.table, epi, Uint63.t Soma_handles.reference, okind)
        event_program) event_plan, process_call, (proc, thread, unit -> unit)
        signal_plan, seconds system_plan, (proc, obj, sock, pipe, flow, stack,
        Uint63.t Soma_handles.promise, Soma_effect.text_buffer) network_plan,
        file_node mapping_plan, map_state)
        Soma_record_e967083c6d070c01d75880fee1e0c4680b960375322353ec8d61331cb1f7f24d.t * (thread
        -> Uint63.t -> Uint63.t Soma_handles.promise)) Soma_effect.entry **)

    let body =
      Soma_effect.export (Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic assemble), (Obj.magic ()))), (fun assemble0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic registers),
        (Obj.magic ()))), (fun registers0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic returned), (Obj.magic ()))),
        (fun returned0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic tracing), (Obj.magic ()))), (fun tracing0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic cstring), (Obj.magic ()))),
        (fun cstring0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic path_log), (Obj.magic ()))), (fun path_log0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic files),
        (Obj.magic ()))), (fun files0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic file_config), (Obj.magic ()))),
        (fun file_config0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic file_perform), (Obj.magic ()))), (fun file_perform0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic io_config),
        (Obj.magic ()))), (fun io_config0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic fd_config), (Obj.magic ()))),
        (fun fd_config0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic event_config), (Obj.magic ()))), (fun event_config0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic wait),
        (Obj.magic ()))), (fun wait0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic process_config),
        (Obj.magic ()))), (fun process_config0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic signal_config), (Obj.magic ()))),
        (fun signal_config0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic system_config), (Obj.magic ()))), (fun system_config0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic network_config),
        (Obj.magic ()))), (fun network_config0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic network), (Obj.magic ()))),
        (fun network0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic mapping_config), (Obj.magic ()))), (fun mapping_config0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic mapping_state),
        (Obj.magic ()))), (fun mapping_state0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic maps), (Obj.magic ()))),
        (fun maps0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic ranges), (Obj.magic ()))), (fun ranges0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic close), (Obj.magic ()))),
        (fun close0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic descriptor), (Obj.magic ()))), (fun descriptor0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic capacity),
        (Obj.magic ()))), (fun capacity0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic bad_descriptor),
        (Obj.magic ()))), (fun bad_descriptor0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic clone), (Obj.magic ()))),
        (fun clone0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic futex), (Obj.magic ()))), (fun futex0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic synchronize), (Obj.magic ()))),
        (fun synchronize0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic unsupported), (Obj.magic ()))), (fun unsupported0 ->
        Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic unsupported_log), (Obj.magic ()))), (fun unsupported_log0 ->
        Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic unsupported_number), (Obj.magic ()))),
        (fun unsupported_number0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic classify), (Obj.magic ()))), (fun classify0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic high_base),
        (Obj.magic ()))), (fun high_base0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic high_top), (Obj.magic ()))),
        (fun high_top0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic dispatch), (Obj.magic ()))), (fun dispatch0 ->
        let routes0 =
          Obj.magic assemble0 registers0 returned0 tracing0 cstring0 path_log0
            files0 file_config0 file_perform0 io_config0 fd_config0 event_config0
            wait0 process_config0 signal_config0 system_config0 network_config0
            network0 mapping_config0 mapping_state0 maps0 ranges0 close0
            descriptor0 capacity0 bad_descriptor0 clone0 futex0 synchronize0
            unsupported0 unsupported_log0 unsupported_number0
        in
        Soma_effect.return (routes0,
        (Obj.magic dispatch0 routes0 classify0 high_base0 high_top0)))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))

    (** val soma_main :
        unit -> ((proc, thread, Uint63.t Soma_handles.promise, (proc, thread,
        file_node, obj, (string, file_node) Soma_effect.table, terminal, seconds,
        (proc, thread, file_node, obj, (string, file_node) Soma_effect.table,
        terminal, seconds) file_completion) file_plan, (proc, fd, obj, file_node,
        (string * file_node) Soma_effect.vector option Soma_handles.reference,
        (string * file_node) Soma_effect.vector, (string, file_node)
        Soma_effect.table, pipe, Soma_effect.text_buffer option
        Soma_handles.reference, Soma_effect.text_buffer, bytes) io_plan, (fd,
        obj, pipe, sock, flow, Uint63.t) fd_plan, (proc, obj, (Uint63.t, epi)
        Soma_effect.table, epi, Uint63.t Soma_handles.reference, okind, Uint63.t)
        event_plan, (proc, obj, (Uint63.t, epi) Soma_effect.table, epi, Uint63.t
        Soma_handles.reference, okind, (proc, obj, (Uint63.t, epi)
        Soma_effect.table, epi, Uint63.t Soma_handles.reference, okind)
        event_program) event_plan, process_call, (proc, thread, unit -> unit)
        signal_plan, seconds system_plan, (proc, obj, sock, pipe, flow, stack,
        Uint63.t Soma_handles.promise, Soma_effect.text_buffer) network_plan,
        file_node mapping_plan, map_state)
        Soma_record_e967083c6d070c01d75880fee1e0c4680b960375322353ec8d61331cb1f7f24d.t * (thread
        -> Uint63.t -> Uint63.t Soma_handles.promise)) Soma_effect.entry **)

    let soma_main _ =
      body

  end in
  Checked.body
(* END SOMA GENERATED KERNEL SYSCALL ROUTING *)

(* ---------------- the thread loop ---------------- *)

let dump = Kernel_runtime_logging.dump Log.err reg Guest.r_esr Guest.r_far Guest.r_pc Guest.r_sp

module Runtime = Kernel_runtime
(* BEGIN SOMA GENERATED KERNEL RUNTIME ASSEMBLY *)
let (runtime_config, (runtime_effects, (run, spawn_thread))) =
  let module Checked : sig
    (* Generated from soma/kernel_runtime_root.soma and its checked .exp; do not edit. *)

    type __ = Obj.t


    val __soma_brand_unit0 : < >


    val __soma_brand_bool : < >


    val __soma_brand_nat : < >


    val __soma_brand_option : < >


    val __soma_brand_prod : < >


    val __soma_brand_list : < >


    val __soma_brand_promise : < >


    val __soma_brand_deferred : < >


    val __soma_brand_reference : < >


    val __soma_brand_exception_value : < >


    val __soma_brand_ascii : < >


    val __soma_brand_string : < >


    val __soma_brand_callback : < >


    val __soma_brand_vector : < >


    val __soma_brand_text_buffer : < >


    val __soma_brand_table : < >


    val __soma_brand_progress : < >


    val __soma_brand_program : < >
    val __soma_brand_entry : < >

    type guest_space = Guest.space

    type guest_context = Guest.ctx

    type proc =
      Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc

    type hvm =
      Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm

    type thread =
      Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread

    type 'e promise_state = 'e Kernel_runtime.runtime_promise_state

    type runtime_config = Kernel_runtime.runtime_config

    type ('t, 'h) runtime_effects = ('t, 'h) Kernel_runtime.effects

    type error_format =
      Soma_callable_52216d5cfb6c600307e02a23e33b79007730fd7cef643e44e5c362ba722ce224.t

    type result_format =
      Soma_callable_d9797b88b38862c72276d20adfa0d8a5240aa2d7749012812ace898ba2a6d1f5.t

    type block_format =
      Soma_callable_cf2467c4272ef4d24b6405ab8fcb4a845da3443426e6f3b8e1d1babdb1606d43.t

    type signal_format =
      Soma_callable_4fbe656905574fb0df586d72305e649b87314bc840afa9315f4915a755d3afaf.t

    type configuration_signature =
      Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> runtime_config

    val configuration_entry : (unit, configuration_signature) Soma_effect.callback

    type make_signature =
      (thread -> unit) -> (guest_space option -> (unit, unit
      Soma_handles.promise) Soma_effect.callback -> unit Soma_handles.promise) ->
      (guest_context -> Uint63.t -> unit) -> (guest_context -> Uint63.t ->
      Uint63.t) -> (guest_context -> Uint63.t -> Uint63.t -> unit) -> Uint63.t
      Soma_handles.reference -> (thread -> Uint63.t -> Uint63.t
      Soma_handles.promise) -> (Uint63.t Soma_handles.promise ->
      Soma_handles.exception_value promise_state) -> bool Soma_handles.reference
      -> (thread -> Uint63.t -> Soma_handles.exception_value -> unit) -> (thread
      -> Uint63.t -> Uint63.t -> unit) -> (thread -> Uint63.t -> unit) -> (thread
      -> Uint63.t -> Uint63.t -> unit) -> (thread -> unit) -> (proc -> Uint63.t
      -> unit) -> (thread -> Uint63.t -> Uint63.t -> Uint63.t -> bool) ->
      Uint63.t Soma_handles.reference -> (Uint63.t -> unit) -> (proc -> Uint63.t
      -> unit) -> (thread, hvm) runtime_effects

    val make_entry : (unit, make_signature) Soma_effect.callback

    type error_signature =
      ((error_format, unit) Soma_effect.callback -> unit) -> thread -> Uint63.t
      -> Soma_handles.exception_value -> unit

    val error_entry : (unit, error_signature) Soma_effect.callback

    type result_signature =
      ((result_format, unit) Soma_effect.callback -> unit) -> (thread -> Uint63.t
      -> Uint63.t) -> thread -> Uint63.t -> Uint63.t -> unit

    val result_entry : (unit, result_signature) Soma_effect.callback

    type block_signature =
      ((block_format, unit) Soma_effect.callback -> unit) -> (thread -> Uint63.t
      -> Uint63.t) -> thread -> Uint63.t -> unit

    val block_entry : (unit, block_signature) Soma_effect.callback

    type signal_signature =
      ((signal_format, unit) Soma_effect.callback -> unit) -> (thread -> Uint63.t
      -> Uint63.t) -> Uint63.t -> thread -> Uint63.t -> Uint63.t -> unit

    val signal_entry : (unit, signal_signature) Soma_effect.callback

    type console_signature = (string -> unit) -> Uint63.t -> unit

    val console_entry : (unit, console_signature) Soma_effect.callback

    type pending_type = thread -> unit

    val pending_value : (unit, pending_type) Soma_effect.callback

    type scope_type =
      guest_space option -> (unit, unit Soma_handles.promise)
      Soma_effect.callback -> unit Soma_handles.promise

    val scope_value : (unit, scope_type) Soma_effect.callback

    type enter_type = guest_context -> Uint63.t -> unit

    val enter_value : (unit, enter_type) Soma_effect.callback

    type read_type = guest_context -> Uint63.t -> Uint63.t

    val read_value : (unit, read_type) Soma_effect.callback

    type write_type = guest_context -> Uint63.t -> Uint63.t -> unit

    val write_value : (unit, write_type) Soma_effect.callback

    type calls_type = Uint63.t Soma_handles.reference

    val calls_value : (unit, calls_type) Soma_effect.callback

    type syscall_type = thread -> Uint63.t -> Uint63.t Soma_handles.promise

    val syscall_value : (unit, syscall_type) Soma_effect.callback

    type observe_type =
      Uint63.t Soma_handles.promise -> Soma_handles.exception_value promise_state

    val observe_value : (unit, observe_type) Soma_effect.callback

    type trace_cell_type = bool Soma_handles.reference

    val trace_cell_value : (unit, trace_cell_type) Soma_effect.callback

    type dump_type = thread -> unit

    val dump_value : (unit, dump_type) Soma_effect.callback

    type deliver_type = thread -> Uint63.t -> Uint63.t -> Uint63.t -> bool

    val deliver_value : (unit, deliver_type) Soma_effect.callback

    type initial_type = Uint63.t Soma_handles.reference

    val initial_value : (unit, initial_type) Soma_effect.callback

    type exit_type = proc -> Uint63.t -> unit

    val exit_value : (unit, exit_type) Soma_effect.callback

    type error_log_type = (error_format, unit) Soma_effect.callback -> unit

    val error_log_value : (unit, error_log_type) Soma_effect.callback

    type result_log_type = (result_format, unit) Soma_effect.callback -> unit

    val result_log_value : (unit, result_log_type) Soma_effect.callback

    type block_log_type = (block_format, unit) Soma_effect.callback -> unit

    val block_log_value : (unit, block_log_type) Soma_effect.callback

    type signal_log_type = (signal_format, unit) Soma_effect.callback -> unit

    val signal_log_value : (unit, signal_log_type) Soma_effect.callback

    type console_write_type = string -> unit

    val console_write_value : (unit, console_write_type) Soma_effect.callback

    type registers_type = thread -> Uint63.t -> Uint63.t

    val registers_value : (unit, registers_type) Soma_effect.callback

    val high_base : (unit, Uint63.t) Soma_effect.callback

    val esr : (unit, Uint63.t) Soma_effect.callback

    val far : (unit, Uint63.t) Soma_effect.callback

    val pc : (unit, Uint63.t) Soma_effect.callback

    val page_value : (unit, proc -> Uint63.t -> Uint63.t) Soma_effect.callback

    val discard : (unit, Uint63.t -> unit) Soma_effect.callback

    type configuration_type = runtime_config

    type effects_type = (thread, hvm) runtime_effects

    val run_entry :
      (unit, effects_type -> configuration_type -> thread -> unit
      Soma_handles.promise) Soma_effect.callback

    val spawn_entry :
      (unit, effects_type -> configuration_type -> thread -> unit)
      Soma_effect.callback

    val body :
      (runtime_config * ((thread, hvm) runtime_effects * ((thread -> unit
      Soma_handles.promise) * (thread -> unit)))) Soma_effect.entry

    val soma_main :
      unit -> (runtime_config * ((thread, hvm) runtime_effects * ((thread -> unit
      Soma_handles.promise) * (thread -> unit)))) Soma_effect.entry

  end = struct
    module Kernel_runtime_root_bindings = struct
      (* Generated by Soma (toplevel/somaOcamlBindings.ml). *)
      (* Each value that a .definition declares, at its declared type. *)

      (* native kernel_runtime_root_primitives.result_entry *)
      let soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_726573756c745f656e747279 : (unit) -> (((Soma_callable_d9797b88b38862c72276d20adfa0d8a5240aa2d7749012812ace898ba2a6d1f5.t, unit) Soma_effect.callback -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Uint63.t -> Uint63.t) -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Uint63.t -> Uint63.t -> unit) =
        fun a0 -> Kernel_runtime_logging.log_result

      (* native kernel_runtime_root_primitives.syscall_value *)
      let soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_73797363616c6c5f76616c7565 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Uint63.t -> Uint63.t Soma_handles.promise) =
        fun a0 -> syscall

      (* native kernel_runtime_root_primitives.make_entry *)
      let soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_6d616b655f656e747279 : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> unit) -> (Guest.space option -> (unit, unit Soma_handles.promise) Soma_effect.callback -> unit Soma_handles.promise) -> (Guest.ctx -> Uint63.t -> unit) -> (Guest.ctx -> Uint63.t -> Uint63.t) -> (Guest.ctx -> Uint63.t -> Uint63.t -> unit) -> Uint63.t Soma_handles.reference -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Uint63.t -> Uint63.t Soma_handles.promise) -> (Uint63.t Soma_handles.promise -> (Soma_handles.exception_value) Kernel_runtime.runtime_promise_state) -> bool Soma_handles.reference -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Uint63.t -> Soma_handles.exception_value -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Uint63.t -> Uint63.t -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Uint63.t -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Uint63.t -> Uint63.t -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Uint63.t -> Uint63.t -> Uint63.t -> bool) -> Uint63.t Soma_handles.reference -> (Uint63.t -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm) Kernel_runtime.effects) =
        fun a0 -> Kernel_runtime_provider.make

      (* native kernel_runtime_root_primitives.spawn_entry *)
      let soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_737061776e5f656e747279 : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm) Kernel_runtime.effects -> Kernel_runtime.runtime_config -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> unit) =
        fun a0 -> Runtime.spawn_thread

      (* native kernel_runtime_root_primitives.console_entry *)
      let soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_636f6e736f6c655f656e747279 : (unit) -> ((string -> unit) -> Uint63.t -> unit) =
        fun a0 -> Kernel_runtime_logging.console

      (* native kernel_runtime_root_primitives.calls_value *)
      let soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_63616c6c735f76616c7565 : (unit) -> (Uint63.t Soma_handles.reference) =
        fun a0 -> syscalls

      (* native kernel_runtime_root_primitives.observe_value *)
      let soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_6f6273657276655f76616c7565 : (unit) -> (Uint63.t Soma_handles.promise -> (Soma_handles.exception_value) Kernel_runtime.runtime_promise_state) =
        fun a0 -> Kernel_runtime_provider.observe

      (* native kernel_runtime_root_primitives.block_log_value *)
      let soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_626c6f636b5f6c6f675f76616c7565 : (unit) -> ((Soma_callable_cf2467c4272ef4d24b6405ab8fcb4a845da3443426e6f3b8e1d1babdb1606d43.t, unit) Soma_effect.callback -> unit) =
        fun a0 -> Log.info

      (* native kernel_runtime_root_primitives.signal_log_value *)
      let soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_7369676e616c5f6c6f675f76616c7565 : (unit) -> ((Soma_callable_4fbe656905574fb0df586d72305e649b87314bc840afa9315f4915a755d3afaf.t, unit) Soma_effect.callback -> unit) =
        fun a0 -> Log.info

      (* native kernel_runtime_root_primitives.run_entry *)
      let soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_72756e5f656e747279 : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm) Kernel_runtime.effects -> Kernel_runtime.runtime_config -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> unit Soma_handles.promise) =
        fun a0 -> Runtime.run

      (* native kernel_runtime_root_primitives.page_value *)
      let soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_706167655f76616c7565 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> Uint63.t) =
        fun a0 -> hvm_page

      (* native kernel_runtime_root_primitives.discard *)
      let soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_64697363617264 : (unit) -> (Uint63.t -> unit) =
        fun a0 -> Stdlib.ignore

      (* native kernel_runtime_root_primitives.result_log_value *)
      let soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_726573756c745f6c6f675f76616c7565 : (unit) -> ((Soma_callable_d9797b88b38862c72276d20adfa0d8a5240aa2d7749012812ace898ba2a6d1f5.t, unit) Soma_effect.callback -> unit) =
        fun a0 -> Log.info

      (* native kernel_runtime_root_primitives.deliver_value *)
      let soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_64656c697665725f76616c7565 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Uint63.t -> Uint63.t -> Uint63.t -> bool) =
        fun a0 -> deliver

      (* native kernel_runtime_root_primitives.scope_value *)
      let soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_73636f70655f76616c7565 : (unit) -> (Guest.space option -> (unit, unit Soma_handles.promise) Soma_effect.callback -> unit Soma_handles.promise) =
        fun a0 -> Guest.with_space

      (* native kernel_runtime_root_primitives.signal_entry *)
      let soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_7369676e616c5f656e747279 : (unit) -> (((Soma_callable_4fbe656905574fb0df586d72305e649b87314bc840afa9315f4915a755d3afaf.t, unit) Soma_effect.callback -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Uint63.t -> Uint63.t) -> Uint63.t -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Uint63.t -> Uint63.t -> unit) =
        fun a0 -> Kernel_runtime_logging.log_signal

      (* native kernel_runtime_root_primitives.registers_value *)
      let soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_7265676973746572735f76616c7565 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Uint63.t -> Uint63.t) =
        fun a0 -> reg

      (* native kernel_runtime_root_primitives.trace_cell_value *)
      let soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_74726163655f63656c6c5f76616c7565 : (unit) -> (bool Soma_handles.reference) =
        fun a0 -> trace

      (* native kernel_runtime_root_primitives.configuration_entry *)
      let soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_636f6e66696775726174696f6e5f656e747279 : (unit) -> (Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> Kernel_runtime.runtime_config) =
        fun a0 -> Kernel_runtime_provider.configuration

      (* native kernel_runtime_root_primitives.error_entry *)
      let soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_6572726f725f656e747279 : (unit) -> (((Soma_callable_52216d5cfb6c600307e02a23e33b79007730fd7cef643e44e5c362ba722ce224.t, unit) Soma_effect.callback -> unit) -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Uint63.t -> Soma_handles.exception_value -> unit) =
        fun a0 -> Kernel_runtime_logging.log_error

      (* native kernel_runtime_root_primitives.read_value *)
      let soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_726561645f76616c7565 : (unit) -> (Guest.ctx -> Uint63.t -> Uint63.t) =
        fun a0 -> Guest.get

      (* native kernel_runtime_root_primitives.block_entry *)
      let soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_626c6f636b5f656e747279 : (unit) -> (((Soma_callable_cf2467c4272ef4d24b6405ab8fcb4a845da3443426e6f3b8e1d1babdb1606d43.t, unit) Soma_effect.callback -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Uint63.t -> Uint63.t) -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Uint63.t -> unit) =
        fun a0 -> Kernel_runtime_logging.log_block

      (* native kernel_runtime_root_primitives.exit_value *)
      let soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_657869745f76616c7565 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> Uint63.t -> unit) =
        fun a0 -> proc_exit

      (* native kernel_runtime_root_primitives.console_write_value *)
      let soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_636f6e736f6c655f77726974655f76616c7565 : (unit) -> (string -> unit) =
        fun a0 -> Guest.console_write

      (* native kernel_runtime_root_primitives.pc *)
      let soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_7063 : (unit) -> (Uint63.t) =
        fun a0 -> Guest.r_pc

      (* native kernel_runtime_root_primitives.esr *)
      let soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_657372 : (unit) -> (Uint63.t) =
        fun a0 -> Guest.r_esr

      (* native kernel_runtime_root_primitives.far *)
      let soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_666172 : (unit) -> (Uint63.t) =
        fun a0 -> Guest.r_far

      (* native kernel_runtime_root_primitives.enter_value *)
      let soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_656e7465725f76616c7565 : (unit) -> (Guest.ctx -> Uint63.t -> unit) =
        fun a0 -> Guest.enter_space

      (* native kernel_runtime_root_primitives.write_value *)
      let soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_77726974655f76616c7565 : (unit) -> (Guest.ctx -> Uint63.t -> Uint63.t -> unit) =
        fun a0 -> Guest.set

      (* native kernel_runtime_root_primitives.initial_value *)
      let soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_696e697469616c5f76616c7565 : (unit) -> (Uint63.t Soma_handles.reference) =
        fun a0 -> init_pid

      (* native kernel_runtime_root_primitives.dump_value *)
      let soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_64756d705f76616c7565 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> unit) =
        fun a0 -> dump

      (* native kernel_runtime_root_primitives.high_base *)
      let soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_686967685f62617365 : (unit) -> (Uint63.t) =
        fun a0 -> Guest.high_base

      (* native kernel_runtime_root_primitives.pending_value *)
      let soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_70656e64696e675f76616c7565 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> unit) =
        fun a0 -> deliver_pending

      (* native kernel_runtime_root_primitives.error_log_value *)
      let soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_6572726f725f6c6f675f76616c7565 : (unit) -> ((Soma_callable_52216d5cfb6c600307e02a23e33b79007730fd7cef643e44e5c362ba722ce224.t, unit) Soma_effect.callback -> unit) =
        fun a0 -> Log.err

      (* native kernel_runtime_provider_primitives.config *)
      let soma_native_6b65726e656c5f72756e74696d655f70726f76696465725f7072696d697469766573_636f6e666967 : (unit) -> (Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> Kernel_runtime.runtime_config) =
        fun a0 -> (fun p0 p1 p2 p3 -> ({ Kernel_runtime.runtime_high_base = p0; Kernel_runtime.runtime_esr = p1; Kernel_runtime.runtime_far = p2; Kernel_runtime.runtime_pc = p3 } : Kernel_runtime.runtime_config))

      (* native kernel_runtime_provider_primitives.window *)
      let soma_native_6b65726e656c5f72756e74696d655f70726f76696465725f7072696d697469766573_77696e646f77 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Guest.space option) =
        fun a0 -> Kernel_process.read_guest_window

      (* native kernel_runtime_provider_primitives.promise_status *)
      let soma_native_6b65726e656c5f72756e74696d655f70726f76696465725f7072696d697469766573_70726f6d6973655f737461747573 : (unit) -> (Uint63.t Soma_handles.promise -> (Uint63.t) Lwt.state) =
        fun a0 -> Lwt.state

      (* native kernel_runtime_provider_primitives.init_pid *)
      let soma_native_6b65726e656c5f72756e74696d655f70726f76696465725f7072696d697469766573_696e69745f706964 : (unit) -> (Uint63.t Soma_handles.reference -> Uint63.t) =
        fun a0 -> Stdlib.( ! )

      (* native kernel_runtime_provider_primitives.read_failure *)
      let soma_native_6b65726e656c5f72756e74696d655f70726f76696465725f7072696d697469766573_726561645f6661696c757265 : ((Uint63.t) Lwt.state) -> (Soma_handles.exception_value option) =
        fun a0 -> match a0 with Lwt.Fail p0 -> Some (p0) | _ -> None

      (* native kernel_runtime_provider_primitives.active_trace *)
      let soma_native_6b65726e656c5f72756e74696d655f70726f76696465725f7072696d697469766573_6163746976655f7472616365 : (unit) -> (bool Soma_handles.reference -> bool) =
        fun a0 -> Stdlib.( ! )

      (* native kernel_runtime_provider_primitives.runtime_pending *)
      let soma_native_6b65726e656c5f72756e74696d655f70726f76696465725f7072696d697469766573_72756e74696d655f70656e64696e67 : (unit) -> ((Soma_handles.exception_value) Kernel_runtime.runtime_promise_state) =
        fun a0 -> Kernel_runtime.Runtime_pending

      (* native kernel_runtime_provider_primitives.context *)
      let soma_native_6b65726e656c5f72756e74696d655f70726f76696465725f7072696d697469766573_636f6e74657874 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Guest.ctx) =
        fun a0 -> (fun (record : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) -> record.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.ctx)

      (* native kernel_runtime_provider_primitives.runtime_return *)
      let soma_native_6b65726e656c5f72756e74696d655f70726f76696465725f7072696d697469766573_72756e74696d655f72657475726e : (Uint63.t) -> ((Soma_handles.exception_value) Kernel_runtime.runtime_promise_state) =
        fun a0 -> Kernel_runtime.Runtime_return a0

      (* native kernel_runtime_provider_primitives.borrow_fault *)
      let soma_native_6b65726e656c5f72756e74696d655f70726f76696465725f7072696d697469766573_626f72726f775f6661756c74 : (unit) -> ((Soma_handles.exception_value, bool) Soma_effect.callback -> Soma_handles.exception_value -> bool) =
        fun a0 -> Fun.id

      (* native kernel_runtime_provider_primitives.read_state *)
      let soma_native_6b65726e656c5f72756e74696d655f70726f76696465725f7072696d697469766573_726561645f7374617465 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc -> ((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> (fun (record : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) -> record.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.process_state)

      (* native kernel_runtime_provider_primitives.increment *)
      let soma_native_6b65726e656c5f72756e74696d655f70726f76696465725f7072696d697469766573_696e6372656d656e74 : (unit) -> (Uint63.t Soma_handles.reference -> unit) =
        fun a0 -> incr

      (* native kernel_runtime_provider_primitives.pid *)
      let soma_native_6b65726e656c5f72756e74696d655f70726f76696465725f7072696d697469766573_706964 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Uint63.t) =
        fun a0 -> Kernel_process.read_pid

      (* native kernel_runtime_provider_primitives.high *)
      let soma_native_6b65726e656c5f72756e74696d655f70726f76696465725f7072696d697469766573_68696768 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm option) =
        fun a0 -> Kernel_process.read_high_memory

      (* native kernel_runtime_provider_primitives.mask *)
      let soma_native_6b65726e656c5f72756e74696d655f70726f76696465725f7072696d697469766573_6d61736b : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Uint63.t) =
        fun a0 -> (fun (record : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) -> record.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.sigmask)

      (* native kernel_runtime_provider_primitives.root *)
      let soma_native_6b65726e656c5f72756e74696d655f70726f76696465725f7072696d697469766573_726f6f74 : (unit) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state -> Uint63.t) =
        fun a0 -> Kernel_process.read_space

      (* native kernel_runtime_provider_primitives.alive *)
      let soma_native_6b65726e656c5f72756e74696d655f70726f76696465725f7072696d697469766573_616c697665 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> bool) =
        fun a0 -> (fun (record : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) -> record.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.alive)

      (* native kernel_runtime_provider_primitives.async *)
      let soma_native_6b65726e656c5f72756e74696d655f70726f76696465725f7072696d697469766573_6173796e63 : (unit) -> ((unit, unit Soma_handles.promise) Soma_effect.callback -> unit) =
        fun a0 -> Lwt.async

      (* native kernel_runtime_provider_primitives.build *)
      let soma_native_6b65726e656c5f72756e74696d655f70726f76696465725f7072696d697469766573_6275696c64 : (unit) -> ((Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> bool) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> bool) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> (unit, unit Soma_handles.promise) Soma_effect.callback -> unit Soma_handles.promise) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Uint63.t -> Uint63.t) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Uint63.t -> Uint63.t -> unit) -> (unit -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Uint63.t -> Uint63.t Soma_handles.promise) -> (Soma_handles.exception_value -> (Soma_handles.exception_value) Kernel_runtime.runtime_error) -> (Uint63.t Soma_handles.promise -> (Soma_handles.exception_value) Kernel_runtime.runtime_promise_state) -> (unit -> unit Soma_handles.promise) -> (unit -> bool) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Uint63.t -> Soma_handles.exception_value -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Uint63.t -> Uint63.t -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Uint63.t -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Uint63.t -> Uint63.t -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm option) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm -> (Uint63.t * Uint63.t)) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm -> Uint63.t -> bool) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Uint63.t -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Uint63.t) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Uint63.t -> Uint63.t -> Uint63.t -> bool) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Uint63.t) -> (unit -> Uint63.t) -> (Uint63.t -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Uint63.t -> unit) -> ((unit, unit Soma_handles.promise) Soma_effect.callback -> unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm) Kernel_runtime.effects) =
        fun a0 -> Kernel_runtime.make_effects

      (* native kernel_runtime_provider_primitives.fault *)
      let soma_native_6b65726e656c5f72756e74696d655f70726f76696465725f7072696d697469766573_6661756c74 : (unit) -> (Soma_handles.exception_value -> (Soma_handles.exception_value) Kernel_runtime.runtime_error) =
        fun a0 -> Kernel_runtime.guest_error

      (* native kernel_runtime_provider_primitives.pages *)
      let soma_native_6b65726e656c5f72756e74696d655f70726f76696465725f7072696d697469766573_7061676573 : (unit) -> (((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state -> (Uint63.t, Uint63.t) Soma_effect.table) =
        fun a0 -> Kernel_memory.live_pages

      (* native kernel_runtime_provider_primitives.other *)
      let soma_native_6b65726e656c5f72756e74696d655f70726f76696465725f7072696d697469766573_6f74686572 : (unit) -> (Soma_handles.exception_value -> (Soma_handles.exception_value) Kernel_runtime.runtime_error) =
        fun a0 -> Kernel_runtime.other_error

      (* native kernel_runtime_provider_primitives.pause *)
      let soma_native_6b65726e656c5f72756e74696d655f70726f76696465725f7072696d697469766573_7061757365 : (unit) -> (unit -> unit Soma_handles.promise) =
        fun a0 -> Lwt.pause

      (* native kernel_runtime_provider_primitives.owner *)
      let soma_native_6b65726e656c5f72756e74696d655f70726f76696465725f7072696d697469766573_6f776e6572 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) =
        fun a0 -> (fun (record : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) -> record.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc)

      (* native kernel_runtime_provider_primitives.range *)
      let soma_native_6b65726e656c5f72756e74696d655f70726f76696465725f7072696d697469766573_72616e6765 : (unit) -> (((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state -> (Uint63.t * Uint63.t)) =
        fun a0 -> Kernel_memory.cow_range

      (* native kernel_runtime_provider_primitives.runtime_fail *)
      let soma_native_6b65726e656c5f72756e74696d655f70726f76696465725f7072696d697469766573_72756e74696d655f6661696c : (Soma_handles.exception_value) -> ((Soma_handles.exception_value) Kernel_runtime.runtime_promise_state) =
        fun a0 -> Kernel_runtime.Runtime_failed a0

      (* native kernel_runtime_provider_primitives.has_page *)
      let soma_native_6b65726e656c5f72756e74696d655f70726f76696465725f7072696d697469766573_6861735f70616765 : (unit) -> ((Uint63.t, Uint63.t) Soma_effect.table -> Uint63.t -> bool) =
        fun a0 -> Hashtbl.mem

      (* native kernel_runtime_provider_primitives.read_memory *)
      let soma_native_6b65726e656c5f72756e74696d655f70726f76696465725f7072696d697469766573_726561645f6d656d6f7279 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm -> ((Uint63.t, Uint63.t) Soma_effect.table) Kernel_memory.space_state) =
        fun a0 -> (fun (record : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm) -> record.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.high_state)

      (* native kernel_runtime_provider_primitives.pending *)
      let soma_native_6b65726e656c5f72756e74696d655f70726f76696465725f7072696d697469766573_70656e64696e67 : (unit) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread -> Uint63.t list) =
        fun a0 -> (fun (record : Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) -> record.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.pending)

      (* native kernel_runtime_provider_primitives.read_return *)
      let soma_native_6b65726e656c5f72756e74696d655f70726f76696465725f7072696d697469766573_726561645f72657475726e : ((Uint63.t) Lwt.state) -> (Uint63.t option) =
        fun a0 -> match a0 with Lwt.Return p0 -> Some (p0) | _ -> None

      (* native kernel_runtime_provider_primitives.guest_fault *)
      let soma_native_6b65726e656c5f72756e74696d655f70726f76696465725f7072696d697469766573_67756573745f6661756c74 : (Soma_handles.exception_value) -> (bool) =
        fun a0 -> match a0 with Guest_layout.Layout.Fault -> true | _ -> false

      (* native kernel_runtime_logging_primitives.thread_owner *)
      let soma_native_6b65726e656c5f72756e74696d655f6c6f6767696e675f7072696d697469766573_7468726561645f6f776e6572 : (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) -> (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) =
        fun a0 -> a0.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc

      (* native kernel_runtime_logging_primitives.proc_state *)
      let soma_native_6b65726e656c5f72756e74696d655f6c6f6767696e675f7072696d697469766573_70726f635f7374617465 : (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> a0.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.process_state

      (* native kernel_runtime_logging_primitives.print_result *)
      let soma_native_6b65726e656c5f72756e74696d655f6c6f6767696e675f7072696d697469766573_7072696e745f726573756c74 : ((Soma_callable_d9797b88b38862c72276d20adfa0d8a5240aa2d7749012812ace898ba2a6d1f5.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * (Uint63.t)))))))) -> (unit) =
        fun (a0, (a1, (a2, (a3, (a4, (a5, (a6, a7))))))) -> Fun.id a0 "[%d/%d] sys %d(%#x, %#x, %#x) = %d" a1 a2 a3 a4 a5 a6 a7

      (* native kernel_runtime_logging_primitives.print_signal *)
      let soma_native_6b65726e656c5f72756e74696d655f6c6f6767696e675f7072696d697469766573_7072696e745f7369676e616c : ((Soma_callable_4fbe656905574fb0df586d72305e649b87314bc840afa9315f4915a755d3afaf.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * (Uint63.t)))))) -> (unit) =
        fun (a0, (a1, (a2, (a3, (a4, a5))))) -> Fun.id a0 "[%d/%d] signal %d at pc=%#x addr=%#x" a1 a2 a3 a4 a5

      (* native kernel_runtime_logging_primitives.process_id *)
      let soma_native_6b65726e656c5f72756e74696d655f6c6f6767696e675f7072696d697469766573_70726f636573735f6964 : (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) -> (Uint63.t) =
        fun a0 -> Kernel_process.read_pid a0

      (* native kernel_runtime_logging_primitives.format_console *)
      let soma_native_6b65726e656c5f72756e74696d655f6c6f6767696e675f7072696d697469766573_666f726d61745f636f6e736f6c65 : ((string) * ((Uint63.t) * (string))) -> (string) =
        fun (a0, (a1, a2)) -> Printf.sprintf "%s[kykeon] guest killed by signal %d; see log above%s" a0 a1 a2

      (* native kernel_runtime_logging_primitives.thread_id *)
      let soma_native_6b65726e656c5f72756e74696d655f6c6f6767696e675f7072696d697469766573_7468726561645f6964 : (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread) -> (Uint63.t) =
        fun a0 -> a0.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.tid

      (* native kernel_runtime_logging_primitives.print_dump *)
      let soma_native_6b65726e656c5f72756e74696d655f6c6f6767696e675f7072696d697469766573_7072696e745f64756d70 : ((Soma_callable_9ee31bf6db74ea3f9fadda3e7e74e5184f590c4b7c17f2d52aff51f53c051b15.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * (Uint63.t))))))))))) -> (unit) =
        fun (a0, (a1, (a2, (a3, (a4, (a5, (a6, (a7, (a8, (a9, a10)))))))))) -> Fun.id a0 "[%d/%d] fault: esr=%#x far=%#x pc=%#x sp=%#x lr=%#x x0=%#x x1=%#x x2=%#x" a1 a2 a3 a4 a5 a6 a7 a8 a9 a10

      (* native kernel_runtime_logging_primitives.explain *)
      let soma_native_6b65726e656c5f72756e74696d655f6c6f6767696e675f7072696d697469766573_6578706c61696e : (Soma_handles.exception_value) -> (string) =
        fun a0 -> Printexc.to_string a0

      (* native kernel_runtime_logging_primitives.print_block *)
      let soma_native_6b65726e656c5f72756e74696d655f6c6f6767696e675f7072696d697469766573_7072696e745f626c6f636b : ((Soma_callable_cf2467c4272ef4d24b6405ab8fcb4a845da3443426e6f3b8e1d1babdb1606d43.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * ((Uint63.t) * (Uint63.t))))))) -> (unit) =
        fun (a0, (a1, (a2, (a3, (a4, (a5, a6)))))) -> Fun.id a0 "[%d/%d] blocks in sys %d(%#x, %#x, %#x)" a1 a2 a3 a4 a5 a6

      (* native kernel_runtime_logging_primitives.print_error *)
      let soma_native_6b65726e656c5f72756e74696d655f6c6f6767696e675f7072696d697469766573_7072696e745f6572726f72 : ((Soma_callable_52216d5cfb6c600307e02a23e33b79007730fd7cef643e44e5c362ba722ce224.t) * ((Uint63.t) * ((Uint63.t) * (string)))) -> (unit) =
        fun (a0, (a1, (a2, a3))) -> Fun.id a0 "[%d] syscall %d raised %s" a1 a2 a3

      (* native kernel_proc_layout_native.read_process_state *)
      let soma_native_6b65726e656c5f70726f635f6c61796f75745f6e6174697665_726561645f70726f636573735f7374617465 : (Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc) -> (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) =
        fun a0 -> a0.Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.process_state

      (* native kernel_proc_layout_native.read_owned_span *)
      let soma_native_6b65726e656c5f70726f635f6c61796f75745f6e6174697665_726561645f6f776e65645f7370616e : (((Uint63.t, Kernel_objects.Layout.fd) Soma_effect.table, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread, (unit) Lwt.u, Guest.space, Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm, (Uint63.t, string) Soma_effect.table) Kernel_process.process_state) -> (((Uint63.t * Uint63.t) * Uint63.t) option) =
        fun a0 -> a0.Kernel_process.proc_owned_space

    end
    (* Generated from soma/kernel_runtime_root.soma and its checked .exp; do not edit. *)

    type __ = Obj.t


    let __soma_brand_unit0 = object end


    let __soma_brand_bool = object end


    let __soma_brand_nat = object end


    let __soma_brand_option = object end


    let __soma_brand_prod = object end


    let __soma_brand_list = object end


    let __soma_brand_promise = object end


    let __soma_brand_deferred = object end


    let __soma_brand_reference = object end


    let __soma_brand_exception_value = object end


    let __soma_brand_ascii = object end


    let __soma_brand_string = object end


    let __soma_brand_callback = object end


    let __soma_brand_vector = object end


    let __soma_brand_text_buffer = object end


    let __soma_brand_table = object end


    let __soma_brand_progress = object end


    let __soma_brand_program = object end
    let __soma_brand_entry = object end

    type guest_space = Guest.space

    type guest_context = Guest.ctx

    type proc =
      Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.proc

    type hvm =
      Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.hvm

    type thread =
      Soma_algebraic_6e3fdc22a431df248e9885b6bb438174b0c44d811f63ce0ad28200187a9210eb.thread

    type 'e promise_state = 'e Kernel_runtime.runtime_promise_state

    type runtime_config = Kernel_runtime.runtime_config

    type ('t, 'h) runtime_effects = ('t, 'h) Kernel_runtime.effects

    type error_format =
      Soma_callable_52216d5cfb6c600307e02a23e33b79007730fd7cef643e44e5c362ba722ce224.t

    type result_format =
      Soma_callable_d9797b88b38862c72276d20adfa0d8a5240aa2d7749012812ace898ba2a6d1f5.t

    type block_format =
      Soma_callable_cf2467c4272ef4d24b6405ab8fcb4a845da3443426e6f3b8e1d1babdb1606d43.t

    type signal_format =
      Soma_callable_4fbe656905574fb0df586d72305e649b87314bc840afa9315f4915a755d3afaf.t

    type configuration_signature =
      Uint63.t -> Uint63.t -> Uint63.t -> Uint63.t -> runtime_config

    (** val configuration_entry :
        (unit, configuration_signature) Soma_effect.callback **)

    let configuration_entry = Kernel_runtime_root_bindings.soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_636f6e66696775726174696f6e5f656e747279

    type make_signature =
      (thread -> unit) -> (guest_space option -> (unit, unit
      Soma_handles.promise) Soma_effect.callback -> unit Soma_handles.promise) ->
      (guest_context -> Uint63.t -> unit) -> (guest_context -> Uint63.t ->
      Uint63.t) -> (guest_context -> Uint63.t -> Uint63.t -> unit) -> Uint63.t
      Soma_handles.reference -> (thread -> Uint63.t -> Uint63.t
      Soma_handles.promise) -> (Uint63.t Soma_handles.promise ->
      Soma_handles.exception_value promise_state) -> bool Soma_handles.reference
      -> (thread -> Uint63.t -> Soma_handles.exception_value -> unit) -> (thread
      -> Uint63.t -> Uint63.t -> unit) -> (thread -> Uint63.t -> unit) -> (thread
      -> Uint63.t -> Uint63.t -> unit) -> (thread -> unit) -> (proc -> Uint63.t
      -> unit) -> (thread -> Uint63.t -> Uint63.t -> Uint63.t -> bool) ->
      Uint63.t Soma_handles.reference -> (Uint63.t -> unit) -> (proc -> Uint63.t
      -> unit) -> (thread, hvm) runtime_effects

    (** val make_entry : (unit, make_signature) Soma_effect.callback **)

    let make_entry = Kernel_runtime_root_bindings.soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_6d616b655f656e747279

    type error_signature =
      ((error_format, unit) Soma_effect.callback -> unit) -> thread -> Uint63.t
      -> Soma_handles.exception_value -> unit

    (** val error_entry : (unit, error_signature) Soma_effect.callback **)

    let error_entry = Kernel_runtime_root_bindings.soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_6572726f725f656e747279

    type result_signature =
      ((result_format, unit) Soma_effect.callback -> unit) -> (thread -> Uint63.t
      -> Uint63.t) -> thread -> Uint63.t -> Uint63.t -> unit

    (** val result_entry : (unit, result_signature) Soma_effect.callback **)

    let result_entry = Kernel_runtime_root_bindings.soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_726573756c745f656e747279

    type block_signature =
      ((block_format, unit) Soma_effect.callback -> unit) -> (thread -> Uint63.t
      -> Uint63.t) -> thread -> Uint63.t -> unit

    (** val block_entry : (unit, block_signature) Soma_effect.callback **)

    let block_entry = Kernel_runtime_root_bindings.soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_626c6f636b5f656e747279

    type signal_signature =
      ((signal_format, unit) Soma_effect.callback -> unit) -> (thread -> Uint63.t
      -> Uint63.t) -> Uint63.t -> thread -> Uint63.t -> Uint63.t -> unit

    (** val signal_entry : (unit, signal_signature) Soma_effect.callback **)

    let signal_entry = Kernel_runtime_root_bindings.soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_7369676e616c5f656e747279

    type console_signature = (string -> unit) -> Uint63.t -> unit

    (** val console_entry : (unit, console_signature) Soma_effect.callback **)

    let console_entry = Kernel_runtime_root_bindings.soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_636f6e736f6c655f656e747279

    type pending_type = thread -> unit

    (** val pending_value : (unit, pending_type) Soma_effect.callback **)

    let pending_value = Kernel_runtime_root_bindings.soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_70656e64696e675f76616c7565

    type scope_type =
      guest_space option -> (unit, unit Soma_handles.promise)
      Soma_effect.callback -> unit Soma_handles.promise

    (** val scope_value : (unit, scope_type) Soma_effect.callback **)

    let scope_value = Kernel_runtime_root_bindings.soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_73636f70655f76616c7565

    type enter_type = guest_context -> Uint63.t -> unit

    (** val enter_value : (unit, enter_type) Soma_effect.callback **)

    let enter_value = Kernel_runtime_root_bindings.soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_656e7465725f76616c7565

    type read_type = guest_context -> Uint63.t -> Uint63.t

    (** val read_value : (unit, read_type) Soma_effect.callback **)

    let read_value = Kernel_runtime_root_bindings.soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_726561645f76616c7565

    type write_type = guest_context -> Uint63.t -> Uint63.t -> unit

    (** val write_value : (unit, write_type) Soma_effect.callback **)

    let write_value = Kernel_runtime_root_bindings.soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_77726974655f76616c7565

    type calls_type = Uint63.t Soma_handles.reference

    (** val calls_value : (unit, calls_type) Soma_effect.callback **)

    let calls_value = Kernel_runtime_root_bindings.soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_63616c6c735f76616c7565

    type syscall_type = thread -> Uint63.t -> Uint63.t Soma_handles.promise

    (** val syscall_value : (unit, syscall_type) Soma_effect.callback **)

    let syscall_value = Kernel_runtime_root_bindings.soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_73797363616c6c5f76616c7565

    type observe_type =
      Uint63.t Soma_handles.promise -> Soma_handles.exception_value promise_state

    (** val observe_value : (unit, observe_type) Soma_effect.callback **)

    let observe_value = Kernel_runtime_root_bindings.soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_6f6273657276655f76616c7565

    type trace_cell_type = bool Soma_handles.reference

    (** val trace_cell_value : (unit, trace_cell_type) Soma_effect.callback **)

    let trace_cell_value = Kernel_runtime_root_bindings.soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_74726163655f63656c6c5f76616c7565

    type dump_type = thread -> unit

    (** val dump_value : (unit, dump_type) Soma_effect.callback **)

    let dump_value = Kernel_runtime_root_bindings.soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_64756d705f76616c7565

    type deliver_type = thread -> Uint63.t -> Uint63.t -> Uint63.t -> bool

    (** val deliver_value : (unit, deliver_type) Soma_effect.callback **)

    let deliver_value = Kernel_runtime_root_bindings.soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_64656c697665725f76616c7565

    type initial_type = Uint63.t Soma_handles.reference

    (** val initial_value : (unit, initial_type) Soma_effect.callback **)

    let initial_value = Kernel_runtime_root_bindings.soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_696e697469616c5f76616c7565

    type exit_type = proc -> Uint63.t -> unit

    (** val exit_value : (unit, exit_type) Soma_effect.callback **)

    let exit_value = Kernel_runtime_root_bindings.soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_657869745f76616c7565

    type error_log_type = (error_format, unit) Soma_effect.callback -> unit

    (** val error_log_value : (unit, error_log_type) Soma_effect.callback **)

    let error_log_value = Kernel_runtime_root_bindings.soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_6572726f725f6c6f675f76616c7565

    type result_log_type = (result_format, unit) Soma_effect.callback -> unit

    (** val result_log_value : (unit, result_log_type) Soma_effect.callback **)

    let result_log_value = Kernel_runtime_root_bindings.soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_726573756c745f6c6f675f76616c7565

    type block_log_type = (block_format, unit) Soma_effect.callback -> unit

    (** val block_log_value : (unit, block_log_type) Soma_effect.callback **)

    let block_log_value = Kernel_runtime_root_bindings.soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_626c6f636b5f6c6f675f76616c7565

    type signal_log_type = (signal_format, unit) Soma_effect.callback -> unit

    (** val signal_log_value : (unit, signal_log_type) Soma_effect.callback **)

    let signal_log_value = Kernel_runtime_root_bindings.soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_7369676e616c5f6c6f675f76616c7565

    type console_write_type = string -> unit

    (** val console_write_value :
        (unit, console_write_type) Soma_effect.callback **)

    let console_write_value = Kernel_runtime_root_bindings.soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_636f6e736f6c655f77726974655f76616c7565

    type registers_type = thread -> Uint63.t -> Uint63.t

    (** val registers_value : (unit, registers_type) Soma_effect.callback **)

    let registers_value = Kernel_runtime_root_bindings.soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_7265676973746572735f76616c7565

    (** val high_base : (unit, Uint63.t) Soma_effect.callback **)

    let high_base = Kernel_runtime_root_bindings.soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_686967685f62617365

    (** val esr : (unit, Uint63.t) Soma_effect.callback **)

    let esr = Kernel_runtime_root_bindings.soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_657372

    (** val far : (unit, Uint63.t) Soma_effect.callback **)

    let far = Kernel_runtime_root_bindings.soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_666172

    (** val pc : (unit, Uint63.t) Soma_effect.callback **)

    let pc = Kernel_runtime_root_bindings.soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_7063

    (** val page_value :
        (unit, proc -> Uint63.t -> Uint63.t) Soma_effect.callback **)

    let page_value = Kernel_runtime_root_bindings.soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_706167655f76616c7565

    (** val discard : (unit, Uint63.t -> unit) Soma_effect.callback **)

    let discard = Kernel_runtime_root_bindings.soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_64697363617264

    type configuration_type = runtime_config

    type effects_type = (thread, hvm) runtime_effects

    (** val run_entry :
        (unit, effects_type -> configuration_type -> thread -> unit
        Soma_handles.promise) Soma_effect.callback **)

    let run_entry = Kernel_runtime_root_bindings.soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_72756e5f656e747279

    (** val spawn_entry :
        (unit, effects_type -> configuration_type -> thread -> unit)
        Soma_effect.callback **)

    let spawn_entry = Kernel_runtime_root_bindings.soma_native_6b65726e656c5f72756e74696d655f726f6f745f7072696d697469766573_737061776e5f656e747279

    (** val body :
        (runtime_config * ((thread, hvm) runtime_effects * ((thread -> unit
        Soma_handles.promise) * (thread -> unit)))) Soma_effect.entry **)

    let body =
      Soma_effect.export (Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic configuration_entry), (Obj.magic ()))),
        (fun configuration_entry0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic make_entry), (Obj.magic ()))), (fun make_entry0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic error_entry),
        (Obj.magic ()))), (fun error_entry0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic result_entry), (Obj.magic ()))),
        (fun result_entry0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic block_entry), (Obj.magic ()))), (fun block_entry0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic signal_entry),
        (Obj.magic ()))), (fun signal_entry0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic console_entry), (Obj.magic ()))),
        (fun console_entry0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic pending_value), (Obj.magic ()))), (fun pending_value0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic scope_value),
        (Obj.magic ()))), (fun scope_value0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic enter_value), (Obj.magic ()))),
        (fun enter_value0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic read_value), (Obj.magic ()))), (fun read_value0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic write_value),
        (Obj.magic ()))), (fun write_value0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic calls_value), (Obj.magic ()))),
        (fun calls_value0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic syscall_value), (Obj.magic ()))), (fun syscall_value0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic observe_value),
        (Obj.magic ()))), (fun observe_value0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic trace_cell_value),
        (Obj.magic ()))), (fun trace_cell_value0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic dump_value), (Obj.magic ()))),
        (fun dump_value0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic deliver_value), (Obj.magic ()))), (fun deliver_value0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic initial_value),
        (Obj.magic ()))), (fun initial_value0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic exit_value), (Obj.magic ()))),
        (fun exit_value0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic error_log_value), (Obj.magic ()))), (fun error_log_value0 ->
        Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic result_log_value), (Obj.magic ()))),
        (fun result_log_value0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic block_log_value), (Obj.magic ()))), (fun block_log_value0 ->
        Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic signal_log_value), (Obj.magic ()))),
        (fun signal_log_value0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic console_write_value), (Obj.magic ()))),
        (fun console_write_value0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic registers_value), (Obj.magic ()))), (fun registers_value0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic high_base),
        (Obj.magic ()))), (fun high_base0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic esr), (Obj.magic ()))),
        (fun esr0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic far), (Obj.magic ()))), (fun far0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic pc), (Obj.magic ()))),
        (fun pc0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic page_value), (Obj.magic ()))), (fun page_value0 ->
        Soma_effect.bind ((Soma_effect.call_callback ((Obj.magic discard),
        (Obj.magic ()))), (fun discard0 -> Soma_effect.bind
        ((Soma_effect.call_callback ((Obj.magic run_entry), (Obj.magic ()))),
        (fun run_entry0 -> Soma_effect.bind ((Soma_effect.call_callback
        ((Obj.magic spawn_entry), (Obj.magic ()))), (fun spawn_entry0 ->
        let configuration =
          Obj.magic configuration_entry0 high_base0 esr0 far0 pc0
        in
        let console = Obj.magic console_entry0 console_write_value0 in
        let page = fun owner address ->
          Obj.magic discard0 (Obj.magic page_value0 owner address)
        in
        let signal =
          Obj.magic signal_entry0 signal_log_value0 registers_value0 pc0
        in
        let block = Obj.magic block_entry0 block_log_value0 registers_value0 in
        let result = Obj.magic result_entry0 result_log_value0 registers_value0 in
        let error = Obj.magic error_entry0 error_log_value0 in
        let effects =
          Obj.magic make_entry0 pending_value0 scope_value0 enter_value0
            read_value0 write_value0 calls_value0 syscall_value0 observe_value0
            trace_cell_value0 error result block signal dump_value0 page
            deliver_value0 initial_value0 console exit_value0
        in
        let run = Obj.magic run_entry0 effects configuration in
        let spawn = Obj.magic spawn_entry0 effects configuration in
        Soma_effect.return (configuration, (effects, (run, spawn))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))

    (** val soma_main :
        unit -> (runtime_config * ((thread, hvm) runtime_effects * ((thread ->
        unit Soma_handles.promise) * (thread -> unit)))) Soma_effect.entry **)

    let soma_main _ =
      body

  end in
  Checked.body
(* END SOMA GENERATED KERNEL RUNTIME ASSEMBLY *)

(* Publish the runtime providers before preparing the first process. *)
let start_init =
  Kernel_runtime_slots.startup spawn_thread_ref do_execve_ref spawn_thread do_execve
    (Kernel_process_live.start_init process_call_effects)
