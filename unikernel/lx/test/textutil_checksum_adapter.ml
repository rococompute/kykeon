(* Native crypto and ordered I/O interpreter for Soma checksum policy. *)
open Lwt.Infix
module P=Textutil_checksum
let native_digest kind text = match kind with
  |P.Digest_md5->Digestif.MD5.(to_hex(digest_string text))
  |P.Digest_sha1->Digestif.SHA1.(to_hex(digest_string text))
  |P.Digest_sha224->Digestif.SHA224.(to_hex(digest_string text))
  |P.Digest_sha256->Digestif.SHA256.(to_hex(digest_string text))
  |P.Digest_sha384->Digestif.SHA384.(to_hex(digest_string text))
  |P.Digest_sha512->Digestif.SHA512.(to_hex(digest_string text))
  |P.Digest_blake2b->Digestif.BLAKE2B.(to_hex(digest_string text))
let digest algo text=native_digest(P.algorithm_kind algo)text
type operations={read:string->(string,string)result Lwt.t;digest:P.digest_kind->string->string;
  out:string->unit Lwt.t;error:string->unit Lwt.t}
let run_from ops action =
  let rec loop=function
    |P.Checksum_done status->Lwt.return status
    |P.Checksum_out(text,next)->ops.out text >>=fun()->loop next
    |P.Checksum_error(text,next)->ops.error text >>=fun()->loop next
    |P.Checksum_read(path,next)->ops.read path >>=fun result->loop(next(match result with Ok text->P.Inl text|Error error->P.Inr error))
    |P.Checksum_digest(kind,text,next)->loop(next(ops.digest kind text))
    |phase->loop(P.checksum_step string_of_int phase)
  in loop action
let run_with ops algo options files=run_from ops(P.checksum_start algo options files)
let options opts : P.checksum_options={
  P.check=Cmd.has opts "c";binary=Cmd.has opts "b";tag=Cmd.has opts "tag";quiet=Cmd.has opts "quiet";
  status=Cmd.has opts "status";ignore_missing=Cmd.has opts "ignore-missing";
}
let run ctx algo opts files=run_with {read=Cmd.read_path ctx;digest=native_digest;out=ctx.Cmd.out;error=ctx.err}algo(options opts)files
