From Stdlib Require Import ZArith Uint63.
Local Open Scope uint63_scope.

Lemma low_bit_values x :
  (x land 1 = 0 \/ x land 1 = 1) /\
  (x land 4 = 0 \/ x land 4 = 4).
Proof.
  assert (H : forall z : Z, ((Z.land z 1 = 0 \/ Z.land z 1 = 1) /\
                              (Z.land z 4 = 0 \/ Z.land z 4 = 4))%Z).
  { intros [|p|p]; do 4 (try destruct p as [p|p|]); vm_compute; tauto. }
  destruct (H (to_Z x)) as [[H1|H1] [H4|H4]];
    split; first [left; apply to_Z_inj; rewrite land_spec'; assumption |
                  right; apply to_Z_inj; rewrite land_spec'; assumption].
Qed.

Theorem counter_ready_bits (readable : bool) (mask : int) :
  (if readable then mask land 5 else mask land 4) =
  ((if andb readable (negb ((mask land 1) =? 0)) then 1 else 0) lor
   (if negb ((mask land 4) =? 0) then 4 else 0)) lor 0.
Proof.
  assert (decompose : mask land 5 = (mask land 1) lor (mask land 4)).
  { apply to_Z_inj. rewrite lor_spec', !land_spec'.
    change (Z.land (to_Z mask) (Z.lor 1 4) = Z.lor (Z.land (to_Z mask) 1) (Z.land (to_Z mask) 4)).
    apply Z.land_lor_distr_r. }
  rewrite decompose. destruct (low_bit_values mask) as [[H1|H1] [H4|H4]]; rewrite H1, H4; destruct readable; reflexivity.
Qed.
