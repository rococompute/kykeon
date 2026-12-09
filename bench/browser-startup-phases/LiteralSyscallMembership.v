From Corelib Require Import PrimInt63.
From Stdlib Require Import List Bool.
Import ListNotations.
Local Open Scope uint63_scope.
Lemma membership_0 (nr : PrimInt63.int) : existsb (PrimInt63.eqb nr) [148;150] = ((PrimInt63.eqb nr 148) || (PrimInt63.eqb nr 150))%bool.
Proof. cbn [existsb]; rewrite Bool.orb_false_r; repeat rewrite Bool.orb_assoc; reflexivity. Qed.
Lemma membership_1 (nr : PrimInt63.int) : existsb (PrimInt63.eqb nr) [174;175] = ((PrimInt63.eqb nr 174) || (PrimInt63.eqb nr 175))%bool.
Proof. cbn [existsb]; rewrite Bool.orb_false_r; repeat rewrite Bool.orb_assoc; reflexivity. Qed.
Lemma membership_2 (nr : PrimInt63.int) : existsb (PrimInt63.eqb nr) [176;177] = ((PrimInt63.eqb nr 176) || (PrimInt63.eqb nr 177))%bool.
Proof. cbn [existsb]; rewrite Bool.orb_false_r; repeat rewrite Bool.orb_assoc; reflexivity. Qed.
Lemma membership_3 (nr : PrimInt63.int) : existsb (PrimInt63.eqb nr) [206;211;212] = ((PrimInt63.eqb nr 206) || (PrimInt63.eqb nr 211) || (PrimInt63.eqb nr 212))%bool.
Proof. cbn [existsb]; rewrite Bool.orb_false_r; repeat rewrite Bool.orb_assoc; reflexivity. Qed.
Lemma membership_4 (nr : PrimInt63.int) : existsb (PrimInt63.eqb nr) [21;22] = ((PrimInt63.eqb nr 21) || (PrimInt63.eqb nr 22))%bool.
Proof. cbn [existsb]; rewrite Bool.orb_false_r; repeat rewrite Bool.orb_assoc; reflexivity. Qed.
Lemma membership_5 (nr : PrimInt63.int) : existsb (PrimInt63.eqb nr) [215;233] = ((PrimInt63.eqb nr 215) || (PrimInt63.eqb nr 233))%bool.
Proof. cbn [existsb]; rewrite Bool.orb_false_r; repeat rewrite Bool.orb_assoc; reflexivity. Qed.
Lemma membership_6 (nr : PrimInt63.int) : existsb (PrimInt63.eqb nr) [23;24;57;80;93;94;99;113;132;134;135;139;160;169;214;278;436] = ((PrimInt63.eqb nr 23) || (PrimInt63.eqb nr 24) || (PrimInt63.eqb nr 57) || (PrimInt63.eqb nr 80) || (PrimInt63.eqb nr 93) || (PrimInt63.eqb nr 94) || (PrimInt63.eqb nr 99) || (PrimInt63.eqb nr 113) || (PrimInt63.eqb nr 132) || (PrimInt63.eqb nr 134) || (PrimInt63.eqb nr 135) || (PrimInt63.eqb nr 139) || (PrimInt63.eqb nr 160) || (PrimInt63.eqb nr 169) || (PrimInt63.eqb nr 214) || (PrimInt63.eqb nr 278) || (PrimInt63.eqb nr 436))%bool.
Proof. cbn [existsb]; rewrite Bool.orb_false_r; repeat rewrite Bool.orb_assoc; reflexivity. Qed.
Lemma membership_7 (nr : PrimInt63.int) : existsb (PrimInt63.eqb nr) [24;57;93;94;221;436] = ((PrimInt63.eqb nr 24) || (PrimInt63.eqb nr 57) || (PrimInt63.eqb nr 93) || (PrimInt63.eqb nr 94) || (PrimInt63.eqb nr 221) || (PrimInt63.eqb nr 436))%bool.
Proof. cbn [existsb]; rewrite Bool.orb_false_r; repeat rewrite Bool.orb_assoc; reflexivity. Qed.
Lemma membership_8 (nr : PrimInt63.int) : existsb (PrimInt63.eqb nr) [293;435] = ((PrimInt63.eqb nr 293) || (PrimInt63.eqb nr 435))%bool.
Proof. cbn [existsb]; rewrite Bool.orb_false_r; repeat rewrite Bool.orb_assoc; reflexivity. Qed.
Lemma membership_9 (nr : PrimInt63.int) : existsb (PrimInt63.eqb nr) [48;56;78;79] = ((PrimInt63.eqb nr 48) || (PrimInt63.eqb nr 56) || (PrimInt63.eqb nr 78) || (PrimInt63.eqb nr 79))%bool.
Proof. cbn [existsb]; rewrite Bool.orb_false_r; repeat rewrite Bool.orb_assoc; reflexivity. Qed.
Lemma membership_10 (nr : PrimInt63.int) : existsb (PrimInt63.eqb nr) [48;56;79] = ((PrimInt63.eqb nr 48) || (PrimInt63.eqb nr 56) || (PrimInt63.eqb nr 79))%bool.
Proof. cbn [existsb]; rewrite Bool.orb_false_r; repeat rewrite Bool.orb_assoc; reflexivity. Qed.
Lemma membership_11 (nr : PrimInt63.int) : existsb (PrimInt63.eqb nr) [63;64] = ((PrimInt63.eqb nr 63) || (PrimInt63.eqb nr 64))%bool.
Proof. cbn [existsb]; rewrite Bool.orb_false_r; repeat rewrite Bool.orb_assoc; reflexivity. Qed.
Lemma membership_12 (nr : PrimInt63.int) : existsb (PrimInt63.eqb nr) [90;91] = ((PrimInt63.eqb nr 90) || (PrimInt63.eqb nr 91))%bool.
Proof. cbn [existsb]; rewrite Bool.orb_false_r; repeat rewrite Bool.orb_assoc; reflexivity. Qed.
