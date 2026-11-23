(* Native typed registration effects. Every caller returns the exact registered
   getter, publishes its original binding, then asks Source for the next stage. *)
module P=Boot_arguments
type ('s,'l,'i,'b,'c,'v,'e)effects={
 string_option:P.string_schema->'s;strings_option:P.strings_schema->'l;
 integer_option:P.integer_schema->'i;flag_false:P.info->'b;
 console_option:('v,'e) P.console_schema->'c}
type ('s,'l,'i,'b,'c,'v,'e)t={effects:('s,'l,'i,'b,'c,'v,'e)effects;console:('v,'e) P.console_schema;mutable stage:P.stage}
let create effects ~raw ~screen ~quiet ~console_values={effects;console=P.console_choices raw screen quiet console_values;stage=P.initial}
let mismatch()=invalid_arg"boot registration schema kind"
let string runner=match P.select runner.console runner.stage with
 |P.String_option spec->let getter=runner.effects.string_option spec in runner.stage<-P.advance runner.stage;getter
 |_->mismatch()
let strings runner=match P.select runner.console runner.stage with
 |P.Strings_option spec->let getter=runner.effects.strings_option spec in runner.stage<-P.advance runner.stage;getter
 |_->mismatch()
let integer runner=match P.select runner.console runner.stage with
 |P.Integer_option spec->let getter=runner.effects.integer_option spec in runner.stage<-P.advance runner.stage;getter
 |_->mismatch()
let flag runner=match P.select runner.console runner.stage with
 |P.Flag_false spec->let getter=runner.effects.flag_false spec in runner.stage<-P.advance runner.stage;getter
 |_->mismatch()
let console runner=match P.select runner.console runner.stage with
 |P.Console_option spec->let getter=runner.effects.console_option spec in runner.stage<-P.advance runner.stage;getter
 |_->mismatch()
