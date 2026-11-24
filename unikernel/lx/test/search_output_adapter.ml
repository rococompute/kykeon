(* Mutable search state/buffer storage and native promise writes. All count,
   context, heading, selection and formatting decisions are generated Soma. *)
module P = Search_output
let run ~out ~get ~set native opts label =
  let buffer = Buffer.create 1024 in
  let rec action = function
    | P.Text_done -> Lwt.return_unit
    | P.Text_more work -> action (P.output_step native opts label work)
    | P.Text_read (field, next) -> action (next (get field))
    | P.Text_set (field, value, next) -> set field value; action (next ())
    | P.Text_emit (text, next) -> Buffer.add_string buffer text; action (next ())
    | P.Text_write text -> out text
    | P.Text_flush -> out (Buffer.contents buffer)
    | P.Text_before (index, ending, any, next) -> action (P.before_step native opts label index ending any next)
  in action (P.output_step native opts label (P.output_start opts))
