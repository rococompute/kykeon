include Disk_read_diagnostics.Make (struct type t = Blk_policy.device end)

let root_string state = read (Blk_policy.Storage.root_string state)
