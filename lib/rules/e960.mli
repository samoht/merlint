(** E960: Path named like a private credential. *)

val shape : string -> string option
(** [shape basename] is what [basename] reads as to a tool that judges a path by
    its name, ignoring case: a PKCS#12 key store for [*.p12] and [*.pfx], an SSH
    private key for [id_rsa*], [id_ed25519*] and [id_ecdsa*]; [None] for any
    other name. *)

val rule : Rule.t
(** [rule] is the E960 rule definition. *)
