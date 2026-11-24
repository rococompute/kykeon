(* Exact Lwt map/bind/async/pick/catch/iteration boundaries over native handles. *)
open Lwt.Infix
module P=Boot_run
type ('t,'w,'h,'g,'f) operations={
 image_end:unit->int;summary:int->int->int->unit;cols:unit->int;rows:unit->int;
 terminal:int->int->'t;notify:'t->unit;console:unit->P.console_mode;raw_output:'t->unit;
 command:unit->string;words:string->string list;log_exec:string list->unit;now:unit->int;
 async:(unit->unit Lwt.t)->unit;sleep_ms:int->unit Lwt.t;keys:unit->string;drive:'t->string->unit Lwt.t;
 stdin_null:unit->bool;cwd:unit->string;init:'t->string list->string list->string->bool->int Lwt.t;
 timeout:unit->int;sleep_seconds:int->unit Lwt.t;pick:P.outcome Lwt.t list->P.outcome Lwt.t;
 elapsed:int->int->'f;show_final:'t->unit;log_exit:int->'f->unit;log_timeout:'f->unit;
 checkpoint:'w->unit Lwt.t;checkpoint_error:exn->unit;dump_paths:unit->string list;
 lookup:string->'h option;kind:'h->'g P.node_kind;read:'h->string Lwt.t;
 entries:'g->string list;sort:string list->string list;dump_file:string->string->unit;
 console_write:string->unit;dump_missing:string->unit;exit:int->unit;
}
let rec mapped_dump ops=function
 |P.Dump_return->()
 |P.Dump_log_file(path,text,next)->ops.dump_file path text;mapped_dump ops(next())
 |P.Dump_console(text,next)->ops.console_write text;mapped_dump ops next
let rec dump_action ops=function
 |P.Dump_lookup(path,next)->dump_action ops(next(ops.lookup path))
 |P.Dump_kind(node,next)->dump_action ops(next(ops.kind node))
 |P.Dump_read(node,path)->ops.read node >|=fun text->mapped_dump ops(P.file_mapping path text)
 |P.Dump_entries(table,next)->dump_action ops(next(ops.entries table))
 |P.Dump_sort(names,next)->dump_action ops(next(ops.sort names))
 |P.Dump_children(path,names)->Lwt_list.iter_s(fun name->dump_action ops(P.dump(P.child_path path name)))names
 |P.Dump_missing path->ops.dump_missing path;Lwt.return_unit
let rec driver ops=function
 |P.Driver_sleep(ms,next)->ops.sleep_ms ms >>=fun()->driver ops next
 |P.Driver_keys(tty,next)->driver ops(next(ops.keys()))
 |P.Driver_run(tty,script)->ops.drive tty script
let rec checkpoint_result ops=function
 |P.Checkpoint_return saved->saved
 |P.Checkpoint_log(error,next)->ops.checkpoint_error error;checkpoint_result ops next
let checkpoint ops workspace=
 Lwt.catch(fun()->ops.checkpoint workspace >|=fun()->checkpoint_result ops P.checkpoint_success)
  (fun error->Lwt.return(checkpoint_result ops(P.checkpoint_failed error)))
let rec run_action_with ops=function
 |P.Run_image_end next->run_action_with ops(next(ops.image_end()))
 |P.Run_summary(count,size,image_end,next)->ops.summary count size image_end;run_action_with ops next
 |P.Run_cols next->run_action_with ops(next(ops.cols()))
 |P.Run_rows next->run_action_with ops(next(ops.rows()))
 |P.Run_terminal(rows,cols,next)->run_action_with ops(next(ops.terminal rows cols))
 |P.Run_notify(tty,next)->ops.notify tty;run_action_with ops next
 |P.Run_console next->run_action_with ops(next(ops.console()))
 |P.Run_raw_output(tty,next)->ops.raw_output tty;run_action_with ops next
 |P.Run_command next->run_action_with ops(next(ops.command()))
 |P.Run_words(command,next)->run_action_with ops(next(ops.words command))
 |P.Run_log_exec(argv,next)->ops.log_exec argv;run_action_with ops next
 |P.Run_now next->run_action_with ops(next(ops.now()))
 |P.Run_async_driver(tty,body,next)->ops.async(fun()->driver ops(body()));run_action_with ops next
 |P.Run_stdin_null next->run_action_with ops(next(ops.stdin_null()))
 |P.Run_cwd next->run_action_with ops(next(ops.cwd()))
 |P.Run_init(tty,argv,env,cwd,stdin_null,next)->let main=ops.init tty argv env cwd stdin_null >|=fun status->P.Exited status in run_action_with ops(next main)
 |P.Run_timeout next->run_action_with ops(next(ops.timeout()))
 |P.Run_timer(seconds,next)->let timer=ops.sleep_seconds seconds >|=fun()->P.Timed_out in run_action_with ops(next timer)
 |P.Run_pick(promises,next)->ops.pick promises >>=fun outcome->run_action_with ops(next outcome)
 |P.Run_elapsed(start,now,next)->run_action_with ops(next(ops.elapsed start now))
 |P.Run_show_final(tty,next)->ops.show_final tty;run_action_with ops next
 |P.Run_log_exit(code,elapsed,next)->ops.log_exit code elapsed;run_action_with ops next
 |P.Run_log_timeout(elapsed,next)->ops.log_timeout elapsed;run_action_with ops next
 |P.Run_checkpoint(workspace,next)->checkpoint ops workspace >>=fun saved->run_action_with ops(next saved)
 |P.Run_saved(saved,next)->Lwt.return saved >>=fun saved->run_action_with ops(next saved)
 |P.Run_dump_paths next->run_action_with ops(next(ops.dump_paths()))
 |P.Run_dumps(paths,next)->Lwt_list.iter_s(fun path->dump_action ops(P.dump path))paths >>=fun()->run_action_with ops next
 |P.Run_exit code->ops.exit code;Lwt.return_unit
 |P.Run_done->Lwt.return_unit
let run ops size count env workspace=run_action_with ops(P.start size count env workspace)
