(* Existing Re AST constructors and strict native conversion/string intrinsics.
   The complete parse grammar and AST preference decisions are generated Soma. *)
module P=Regex_parser
let intrinsics : Re.t P.intrinsics={
 P.r_alpha=Re.alpha;r_digit=Re.digit;r_alnum=Re.alnum;r_upper=Re.upper;r_lower=Re.lower;r_space=Re.space;
 r_blank=Re.blank;r_punct=Re.punct;r_print=Re.print;r_graph=Re.graph;r_cntrl=Re.cntrl;r_xdigit=Re.xdigit;r_word=Re.wordc;
 r_any=Re.any;r_notnl=Re.notnl;r_bos=Re.bos;r_eos=Re.eos;r_bow=Re.bow;r_eow=Re.eow;r_not_boundary=Re.not_boundary;
 r_literal=Re.str;r_longest=Re.longest;r_char=Re.char;r_range=Re.rg;r_alt=Re.alt;r_complement=Re.compl;r_sequence=Re.seq;
 r_repeat=Re.rep;r_repeat_one=Re.rep1;r_optional=Re.opt;r_repeat_count=Re.repn;
 r_greedy=Re.greedy;r_nongreedy=Re.non_greedy;r_group=(fun r->Re.group r);r_nocase=Re.no_case;
 native_integer=int_of_string;native_integer_option=int_of_string_opt;native_character=Char.chr;native_find=String.index_from_opt;
}
let result ~position ~fail = function
 |P.Parsed(value,next)->position:=next;value
 |P.Parse_failed(message,next)->position:=next;fail message;assert false
let scan ~position ~get_position ~step ~fail initial =
 let rec run state=match step state with
 |P.Scanner_more next->position:=get_position next;run next
 |P.Scanner_done value->result ~position ~fail value
 in run initial
let posix_class_with native ~fail name=match P.posix_class native name with Some set->set|None->fail(P.class_error name);assert false
let hex_escape_with native text ~position ~fail=result ~position ~fail(P.hex_escape native text !position)
let bracket_with native syntax text ~position ~fail=
 let state=P.bracket_start text !position in
 position:=state.P.bracket_position;
 scan ~position ~get_position:(fun state->state.P.bracket_position) ~step:(P.bracket_step native syntax text) ~fail state
let interval_with native text ~escaped ~position ~fail=
 scan ~position ~get_position:(fun state->state.P.interval_position) ~step:(P.interval_step native text escaped) ~fail(P.interval_start_at !position)

let parse_with native syntax text ~fail=
 let position=ref 0 in
 scan ~position ~get_position:(fun state->state.P.parser_position) ~step:(P.parser_step native syntax text) ~fail(P.parser_start())
