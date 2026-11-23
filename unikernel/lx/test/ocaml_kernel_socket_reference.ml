(* Original socket policies at 47094ff; only primitive instrumentation and
   descriptor-view wrappers differ from production at that checkpoint. *)
module Guest = struct
  exception Fault
  type event = Read32 of int | Peek of int * int | Zero of int * int * int
    | Store16 of int * int | Store32 of int * int | Poke of int * string | Parse of string | Clear
  let events = ref []
  let fail_at = ref None
  let index = ref 0
  let memory = Hashtbl.create 256
  let read32 = ref (fun _ -> 0)
  let cleared = ref false
  let emit event =
    events := event :: !events;
    let i = !index in incr index;
    if Some i = !fail_at then raise Fault
  let byte a = Option.value (Hashtbl.find_opt memory a) ~default:'\000'
  let put a text = String.iteri (fun i c -> Hashtbl.replace memory (a+i) c) text
  let get_u32 a = emit (Read32 a); !read32 a
  let peek a n = emit (Peek (a,n)); String.init n (fun i -> byte (a+i))
  let memset a v n = emit (Zero(a,v,n)); put a (String.make n (Char.chr v))
  let set_u16 a v = emit (Store16(a,v)); let b=Bytes.create 2 in Bytes.set_uint16_le b 0 (v land 65535); put a (Bytes.to_string b)
  let set_u32 a v = emit (Store32(a,v)); let b=Bytes.create 4 in Bytes.set_int32_le b 0 (Int32.of_int v); put a (Bytes.to_string b)
  let poke a text = emit (Poke(a,text)); put a text
  let parse text = emit (Parse text); int_of_string_opt text
  let clear_error () = emit Clear; cleared := true
end
let int_of_string text = Guest.emit (Guest.Parse text); Stdlib.int_of_string text
let capture ?failure ~initial ~reader f =
  Hashtbl.clear Guest.memory; List.iter (fun (a,s) -> Guest.put a s) initial;
  Guest.events := []; Guest.fail_at := failure; Guest.index := 0; Guest.read32 := reader; Guest.cleared := false;
  let result = try Ok(f ()) with Guest.Fault -> Error "fault"
    | Failure s -> Error ("failure:"^s) | Invalid_argument s -> Error ("invalid:"^s) in
  let memory = Hashtbl.fold (fun a c acc -> (a,c)::acc) Guest.memory [] |> List.sort compare in
  result, List.rev !(Guest.events), memory, !(Guest.cleared)
let ret x = x
let enoprotoopt = 92 and efault = 14 and ebadf = 9
type pair = { creator_pid : int }
type internet = { stype : int; mutable serr : int }
type view = Missing | Pair of pair | Internet of internet | Other
let read_sockaddr a =
  if a = 0 then None
  else
    let fam = Guest.get_u32 a land 0xffff in
    let port = let b = Guest.peek (a + 2) 2 in (Char.code b.[0] lsl 8) lor Char.code b.[1] in
    let quad s o = Printf.sprintf "%d.%d.%d.%d" (Char.code s.[o]) (Char.code s.[o + 1]) (Char.code s.[o + 2]) (Char.code s.[o + 3]) in
    if fam = 2 then Some (quad (Guest.peek (a + 4) 4) 0, port)
    else if fam = 10 then
      let b = Guest.peek (a + 8) 16 in
      if String.sub b 0 12 = "\000\000\000\000\000\000\000\000\000\000\255\255" then Some (quad b 12, port)
      else if b = String.make 15 '\000' ^ "\001" then Some ("127.0.0.1", port)
      else None
    else None

let write_sockaddr domain a lenp ip port =
  if a <> 0 then begin
    let parts = List.map int_of_string (String.split_on_char '.' ip) in
    let pb = Printf.sprintf "%c%c" (Char.chr (port lsr 8)) (Char.chr (port land 255)) in
    let q = String.concat "" (List.map (fun x -> String.make 1 (Char.chr x)) parts) in
    if domain = 10 then begin
      Guest.memset a 0 28;
      Guest.set_u16 a 10;
      Guest.poke (a + 2) pb;
      Guest.poke (a + 8) ("\000\000\000\000\000\000\000\000\000\000\255\255" ^ q);
      if lenp <> 0 then Guest.set_u32 lenp 28
    end
    else begin
      Guest.memset a 0 16;
      Guest.set_u16 a 2;
      Guest.poke (a + 2) pb;
      Guest.poke (a + 4) q;
      if lenp <> 0 then Guest.set_u32 lenp 16
    end
  end

let get_option view level option datap lenp =
      let a = function 1 -> level | 2 -> option | 3 -> datap | 4 -> lenp | _ -> assert false in
      match view with
      | Pair s ->
          let values = match (a 1, a 2) with
            | (1, 3) | (1, 39) -> Some [1] (* SOCK_STREAM / AF_UNIX *)
            | (1, 4) | (1, 30) | (1, 38) -> Some [0] (* error, acceptconn, protocol *)
            | (1, 7) | (1, 8) -> Some [65536]
            (* Linux captures the creator's credentials when socketpair is
               created. They survive descriptor inheritance across fork. *)
            | (1, 17) -> Some [s.creator_pid; 1000; 1000] (* SO_PEERCRED *)
            | _ -> None in
          (match values with
          | None -> ret (-enoprotoopt)
          | Some _ when a 4 = 0 -> ret (-efault)
          | Some values ->
              let bytes = Bytes.create (4 * List.length values) in
              List.iteri (fun i v -> Bytes.set_int32_le bytes (4 * i) (Int32.of_int v)) values;
              let len = min (Guest.get_u32 (a 4)) (Bytes.length bytes) in
              if len > 0 && a 3 = 0 then ret (-efault)
              else begin
                if len > 0 then Guest.poke (a 3) (Bytes.sub_string bytes 0 len);
                Guest.set_u32 (a 4) len;
                ret 0
              end)
      | Internet k ->
          let v = match (a 1, a 2) with (1, 4) -> let e = k.serr in Guest.clear_error (); k.serr <- 0; e | (1, 3) -> k.stype | (1, 7) | (1, 8) -> 65536 | _ -> 0 in
          if a 3 <> 0 then Guest.set_u32 (a 3) v;
          if a 4 <> 0 then Guest.set_u32 (a 4) 4;
          ret 0
      | Other -> if a 3 <> 0 then Guest.set_u32 (a 3) 0; ret 0
      | Missing -> ret (-ebadf)
