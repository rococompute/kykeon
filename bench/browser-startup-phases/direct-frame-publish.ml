    | Memory_publish (owner, space, page, frame, result) ->
      if ops.space_map space page frame then begin
        ops.store_page owner page frame;
        result
      end else raise ops.fault
