(* Frozen pre-migration executor, test-only differential reference. *)
(* Native channel records and function application. Promises are opaque values;
   this synchronous interpreter neither maps nor binds provider/caller results. *)
module P=Shell_channel
type ('i,'c,'r,'w,'pr,'pw)effects={
 writer:'i->int->'w;reader:'i->int->'r;default:'r->'w->'c;
 channels:'i->(int*'c)list;input:'c->'r;output:'c->'w;
 call_read:'r->int->'pr;call_write:'w->string->'pw;
}
let rec run : 'i 'c 'r 'w 'pr 'pw 'a. ('i,'c,'r,'w,'pr,'pw)effects->('i,'c,'r,'w,'pr,'pw,'a)P.action->'a=fun e current->match current with
 |P.Done value->value
 |P.Writer(io,fd,next)->run e(next(e.writer io fd))
 |P.Reader(io,fd,next)->run e(next(e.reader io fd))
 |P.Default(reader,writer,next)->run e(next(e.default reader writer))
 |P.Channels(io,next)->run e(next(e.channels io))
 |P.Input(channel,next)->run e(next(e.input channel))
 |P.Output(channel,next)->run e(next(e.output channel))
 |P.Call_read(reader,length,next)->run e(next(e.call_read reader length))
 |P.Call_write(writer,text,next)->run e(next(e.call_write writer text))
let channel e io fd=run e(P.channel_start io fd)
let read e io fd length=run e(P.read_start io fd length)
let write e io fd text=run e(P.write_start io fd text)
let set native io fd value=P.set_channel native io fd value
