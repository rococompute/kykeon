(* Frozen Guest translation/traversal from 4657d2b. Only current-space,
   page, callback and raw-length primitives are supplied by the host test. *)
exception Fault
exception Stop
let observing=ref true
let events=ref []
let ordinal=ref 0
let fault=ref None
let maximum_events=ref 200
let emit name values=if !observing then(events:=(name,values):: !events;let current= !ordinal in incr ordinal;
 if Some current= !fault then raise Fault;if current>= !maximum_events then raise Stop)
type space = { lo : int; hi : int; delta : int; page : int -> int; cow_lo : int; cow_hi : int }

let active:space option ref=ref None
let alternate:space option ref=ref None
let rotating=ref false
let current_space()=emit "current"[];let answer= !active in if !rotating then active:= !alternate;answer
let raw_answer=ref 0
let raw_strlen address maximum=emit "strlen"[address;maximum];match !raw_answer with
 |0->maximum|1->min 3 maximum|2-> -1|3->maximum+1|_->0
let high_base=0x2_0000_0000
let high_top=0x100_0000_0000

let xl sp a =
  if a >= high_base || (a >= sp.cow_lo && a < sp.cow_hi) then sp.page a + (a land 0xfff)
  else if a >= sp.lo && a < sp.hi then a + sp.delta
  else a

let tr a = match current_space () with Some sp -> xl sp a | None -> a

(* the end of the translation run containing [a] *)
let run_end sp a =
  if a >= high_base || (a >= sp.cow_lo && a < sp.cow_hi) then (a lor 0xfff) + 1
  else List.fold_left (fun acc b -> if b > a && b < acc then b else acc) high_base [ sp.lo; sp.hi; sp.cow_lo; sp.cow_hi ]

(* apply [f phys off len] to the translated pieces of [a, a+len) *)
let pieces a len f =
  match current_space () with
  | None -> f a 0 len
  | Some sp ->
      let stop = a + len in
      let rec go s =
        if s < stop then begin
          let e = min stop (run_end sp s) in
          f (xl sp s) (s - a) (e - s);
          go e
        end
      in
      go a


let strlen a max =
  match current_space () with
  | None -> raw_strlen a max
  | Some sp ->
      let rec go a acc rem =
        let chunk = min rem (run_end sp a - a) in
        let n = raw_strlen (xl sp a) chunk in
        if n < chunk || chunk >= rem then acc + n else go (a + chunk) (acc + chunk) (rem - chunk)
      in
      go a 0 max
