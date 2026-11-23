(* Genuine user callbacks and natural GC alarms; no leaf namespaces are replaced. *)
let refs:Obj.t Weak.t array ref=ref[||]
let states:(string*bool list)list ref=ref[]
let alarm:Gc.alarm option ref=ref None
let before_output=ref false
let sampled:bool list list ref=ref[]
let vector()=Array.to_list(Array.map(fun slot->Weak.check slot 0)!refs)
let observe phase=
 if not(List.mem_assoc phase !states)then begin
  Gc.full_major();Gc.full_major();states:=(phase,vector())::!states
 end
let watch values=
 refs:=Array.of_list(List.map(fun value->let slot=Weak.create 1 in Weak.set slot 0(Some value);slot)values);
 states:=[];sampled:=[]
let sample()=if !before_output then let state=vector()in if not(List.mem state !sampled)then sampled:=state::!sampled
let stop()=Option.iter Gc.delete_alarm !alarm;alarm:=None;before_output:=false
