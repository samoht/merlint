(** E005: Long Functions. *)

val rule : Rule.t
(** [rule] is the E005 rule definition. A finding's measure is the function's
    line count: a gate that compares two readings of a change counts a long
    function the change lengthens as a new finding, even when it was already
    over its threshold, and one it shortens or leaves as long as not. *)
