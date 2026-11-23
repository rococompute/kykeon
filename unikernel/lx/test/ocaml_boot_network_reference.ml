(* Frozen Net_of.make from d8c3bb9, with fake stack primitives only. *)
open Lwt.Infix
exception Fault
let context=Lwt.new_key()
let events=ref[] and calls=ref 0 and fault_after=ref None and fault_kind=ref 0 and generation=ref 0
let emit text=
 events:=(Printf.sprintf "%d:%d:%s"(Option.value~default:(-1)(Lwt.get context))!generation text)::!events;
 let n= !calls in incr calls;if Some n= !fault_after then match !fault_kind with 0->raise Fault|1->failwith"network injected"|_->invalid_arg"network injected"
let reset ?after ?(kind=0)()=events:=[];calls:=0;fault_after:=after;fault_kind:=kind;generation:=0
module Raw_ipaddr=Ipaddr
module Raw_cstruct=Cstruct
type operations=(Ipaddr.t,int,int,int,Cstruct.t,int,Ipaddr.Prefix.t,string,string,(unit,string)result)Boot_network_adapter.operations
let effects:operations option ref=ref None
let ops()=Option.get !effects
module Ipaddr=struct
 include Ipaddr
 let of_string_exn text=(ops()).address text
 let to_string address=(ops()).address_text address
 module Prefix=struct include Ipaddr.Prefix let address prefix=(ops()).prefix_address prefix end
end
module Cstruct=struct
 include Cstruct
 let of_string text=(ops()).to_buffer text
 let to_string buffer=(ops()).to_text buffer
end
let dummy=Raw_ipaddr.of_string_exn "1.1.1.1"
module S=struct
 let tcp _=(ops()).tcp() let udp _=(ops()).udp() let ip _=(ops()).ip()
 module TCP=struct
  let create_connection stack destination=(ops()).connect stack destination
  let read flow=(ops()).read flow
  let write flow buffer=(ops()).write flow buffer
  let close flow=(ops()).close flow
  let pp_error formatter error=emit("error:"^error);Fmt.string formatter error
  let pp_write_error formatter error=emit("write-error:"^error);Fmt.string formatter error
 end
 module UDP=struct
  let write ~src_port ~dst ~dst_port stack buffer=(ops()).send stack src_port dst dst_port buffer
  let listen stack ~port callback=(ops()).listen stack port(fun address source buffer->callback ~src:address ~dst:dummy ~src_port:source buffer)
 end
 module IP=struct let configured_ips stack=(ops()).prefixes stack end
end
module Lx=struct module Net=Net end
  let make s : Lx.Net.t =
    let ip_of str = Ipaddr.of_string_exn str in
    {
      connect =
        (fun ip port ->
          S.TCP.create_connection (S.tcp s) (ip_of ip, port) >|= function
          | Error e -> Error (Fmt.to_to_string S.TCP.pp_error e)
          | Ok flow ->
              Ok
                {
                  Lx.Net.read =
                    (fun () ->
                      S.TCP.read flow >|= function
                      | Ok (`Data cs) -> `Data (Cstruct.to_string cs)
                      | Ok `Eof -> `Eof
                      | Error e -> `Error (Fmt.to_to_string S.TCP.pp_error e));
                  write =
                    (fun d ->
                      S.TCP.write flow (Cstruct.of_string d) >|= function
                      | Ok () -> Ok ()
                      | Error e -> Error (Fmt.to_to_string S.TCP.pp_write_error e));
                  close = (fun () -> S.TCP.close flow);
                });
      udp_send =
        (fun ~src_port ip port d ->
          S.UDP.write ~src_port ~dst:(ip_of ip) ~dst_port:port (S.udp s) (Cstruct.of_string d) >|= fun _ -> ());
      udp_listen =
        (fun port cb ->
          S.UDP.listen (S.udp s) ~port (fun ~src ~dst:_ ~src_port buf ->
              cb (Ipaddr.to_string src) src_port (Cstruct.to_string buf);
              Lwt.return_unit));
      local_ip =
        (fun () ->
          match S.IP.configured_ips (S.ip s) with
          | p :: _ -> Ipaddr.Prefix.address p |> Ipaddr.to_string
          | [] -> "0.0.0.0");
    }
