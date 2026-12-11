///|
test "DbgTargetBus monotonic target IDs, enter/current, routing, and close" {
  let bus = @devtools.DbgTargetBus::new()
  assert_eq(bus.current_target(), 0L)
  assert_eq(bus.primary_target(), 0L)

  let t1 = bus.open_target()
  let t2 = bus.open_target()
  assert_eq(t1, 1L)
  assert_eq(t2, 2L)
  assert_eq(bus.primary_target(), t1)
  assert_true(bus.is_open(t1))
  assert_true(bus.is_open(t2))

  assert_eq(bus.enter_target(t1), 0L)
  assert_eq(bus.current_target(), t1)
  assert_eq(bus.enter_target(t2), t1)
  assert_eq(bus.current_target(), t2)

  // Unknown/closed target cannot be entered or routed.
  assert_eq(bus.enter_target(999L), t2)
  assert_eq(bus.current_target(), t2)
  assert_false(bus.route_target(999L))
  assert_true(bus.route_target(t1))
  assert_true(bus.is_routed(t1))
  assert_false(bus.is_routed(t2))

  // Closing primary promotes oldest remaining open target; IDs remain monotonic.
  assert_true(bus.close_target(t1))
  assert_false(bus.is_open(t1))
  assert_eq(bus.primary_target(), t2)
  assert_eq(bus.current_target(), t2)

  assert_true(bus.close_target(t2))
  assert_eq(bus.current_target(), 0L)
  assert_eq(bus.primary_target(), 0L)

  let t3 = bus.open_target()
  assert_eq(t3, 3L)
  assert_eq(bus.primary_target(), t3)
}

///|
test "DbgTargetBus succeed_target preserves targetId across HMR and bumps generation" {
  let bus = @devtools.DbgTargetBus::new()
  let t = bus.open_target()
  let _ = bus.enter_target(t)
  assert_true(bus.route_target(t))
  assert_eq(bus.generation(t), 1)
  assert_true(bus.cache_script(t, "s1", "file:///old.js", "console.log(1)"))
  assert_true(bus.push_inbound(t, "{\"t\":\"replay\",\"frames\":[]}"))

  assert_eq(bus.succeed_target(t), Some(2))
  assert_eq(bus.generation(t), 2)
  assert_true(bus.is_open(t))
  assert_true(bus.is_routed(t))
  assert_eq(bus.current_target(), t)
  assert_eq(bus.primary_target(), t)
  // Stale scripts from old generation are cleared while queued replay line remains.
  assert_eq(bus.script_source(t, "s1"), None)
  assert_eq(bus.take_inbound(t), Some("{\"t\":\"replay\",\"frames\":[]}"))

  assert_eq(bus.succeed_target(t), Some(3))
  assert_eq(bus.succeed_target(999L), None)
}

///|
test "DbgTargetBus inbound and outbound queues trim lines and enforce 1024 cap" {
  let bus = @devtools.DbgTargetBus::new()
  let t = bus.open_target()

  // Empty or CR/LF-only lines are ignored.
  assert_false(bus.push_inbound(t, ""))
  assert_false(bus.push_inbound(t, "\r\n"))
  assert_false(bus.push_engine_outbound(t, "\n"))

  // Line endings are stripped cleanly.
  assert_true(bus.push_inbound(t, "hello\r\n"))
  assert_eq(bus.take_inbound(t), Some("hello"))
  assert_eq(bus.take_inbound(t), None)

  // Fill inbound and outbound up to DBG_QUEUE_CAP (1024).
  let mut i = 0
  while i < @devtools.DBG_QUEUE_CAP {
    assert_true(bus.push_inbound(t, "in-\{i}"))
    assert_true(bus.push_engine_outbound(t, "out-\{i}"))
    i = i + 1
  }
  assert_eq(bus.inbound_len(t), @devtools.DBG_QUEUE_CAP)
  assert_eq(bus.outbound_len(t), @devtools.DBG_QUEUE_CAP)

  // 1025th entry overflows and is rejected without growing queue.
  assert_false(bus.push_inbound(t, "in-overflow"))
  assert_false(bus.push_engine_outbound(t, "out-overflow"))
  assert_eq(bus.inbound_dropped(t), 1)
  assert_eq(bus.outbound_dropped(t), 1)
  assert_eq(bus.inbound_len(t), @devtools.DBG_QUEUE_CAP)
  assert_eq(bus.outbound_len(t), @devtools.DBG_QUEUE_CAP)

  // FIFO order preserved; draining frees capacity for new lines.
  assert_eq(bus.take_inbound(t), Some("in-0"))
  assert_eq(bus.take_outbound(t), Some("out-0"))
  assert_true(bus.push_inbound(t, "in-next"))
  assert_true(bus.push_engine_outbound(t, "out-next"))

  let mut j = 1
  while j < @devtools.DBG_QUEUE_CAP {
    assert_eq(bus.take_inbound(t), Some("in-\{j}"))
    assert_eq(bus.take_outbound(t), Some("out-\{j}"))
    j = j + 1
  }
  assert_eq(bus.take_inbound(t), Some("in-next"))
  assert_eq(bus.take_outbound(t), Some("out-next"))
  assert_eq(bus.take_inbound(t), None)
  assert_eq(bus.take_outbound(t), None)
}

///|
test "Process-wide dbg bridge helpers sync outbound and flush inbound" {
  @devtools.dbg_bus_reset()
  @devtools.dbg_transport_clear()
  defer @devtools.dbg_bus_reset()
  defer @devtools.dbg_transport_clear()

  let t = @devtools.dbg_bind_product_target()
  assert_true(t > 0L)
  assert_eq(@devtools.dbg_current_target(), t)
  assert_eq(@devtools.dbg_primary_target(), t)

  assert_true(
    @devtools.dbg_push_engine_outbound(t, "{\"method\":\"Debugger.paused\"}\n"),
  )
  @devtools.dbg_sync_from_native(t)
  assert_eq(@devtools.dbg_take_outbound(t), None)
  assert_eq(@devtools.dbg_poll(), "{\"method\":\"Debugger.paused\"}")
  assert_eq(@devtools.dbg_poll(), "")

  @devtools.dbg_append_line_to_native(
    t, "{\"id\":1,\"method\":\"Debugger.resume\"}",
  )
  assert_eq(
    @devtools.dbg_take_inbound(t),
    Some("{\"id\":1,\"method\":\"Debugger.resume\"}"),
  )

  // dbg_flush_to_native drains dbg_transport outbox into target inbound.
  @devtools.dbg_send("{\"method\":\"Runtime.consoleAPICalled\"}")
  @devtools.dbg_flush_to_native(t)

  assert_eq(@devtools.dbg_succeed_target(t), Some(2))
  assert_eq(@devtools.dbg_target_generation(t), 2)
  assert_true(@devtools.dbg_route_target(t))
  assert_true(@devtools.dbg_close_target(t))
  assert_eq(@devtools.dbg_current_target(), 0L)
}

///|
test "CdpScriptCache enforces 64-script and 32 MiB byte caps with LRU eviction" {
  // Default limits match CDP spec (64 scripts / 32 MiB).
  let default_cache = @devtools.CdpScriptCache::new()
  assert_eq(default_cache.max_scripts(), 64)
  assert_eq(default_cache.max_bytes(), 32 * 1024 * 1024)

  // 64-script cap + LRU promotion on read.
  let mut i = 0
  while i < 64 {
    assert_true(default_cache.put("id-\{i}", "file:///s\{i}.js", "src-\{i}"))
    i = i + 1
  }
  assert_eq(default_cache.len(), 64)
  // Touch id-0 so id-1 becomes LRU.
  assert_eq(default_cache.get_source("id-0"), Some("src-0"))
  assert_true(default_cache.put("id-64", "file:///s64.js", "src-64"))
  assert_eq(default_cache.len(), 64)
  assert_true(default_cache.contains("id-0"))
  assert_false(default_cache.contains("id-1"))
  assert_true(default_cache.contains("id-64"))

  // Byte-cap eviction + update + oversized entry rejection.
  let byte_cache = @devtools.CdpScriptCache::new(max_scripts=64, max_bytes=16)
  assert_true(byte_cache.put("a", "file:///a.js", "12345678")) // 8B
  assert_true(byte_cache.put("b", "file:///b.js", "abcdefgh")) // 8B -> 16B
  assert_eq(byte_cache.total_bytes(), 16)
  // Touch "a" so "b" is evicted when "c" (6B) arrives.
  assert_eq(byte_cache.get_source("a"), Some("12345678"))
  assert_true(byte_cache.put("c", "file:///c.js", "uvwxyz"))
  assert_true(byte_cache.contains("a"))
  assert_false(byte_cache.contains("b"))
  assert_true(byte_cache.contains("c"))
  assert_eq(byte_cache.total_bytes(), 14)

  // Updating an existing script adjusts total_bytes accurately.
  assert_true(byte_cache.put("a", "file:///a.js", "1234"))
  assert_eq(byte_cache.total_bytes(), 10)

  // Oversized single script (> max_bytes) is rejected without evicting existing entries.
  assert_false(byte_cache.put("huge", "file:///huge.js", "0123456789abcdefg"))
  assert_true(byte_cache.contains("a"))
  assert_true(byte_cache.contains("c"))
}

///|
test "DbgTargetBus answers Debugger.getScriptSource from CdpScriptCache while paused" {
  let bus = @devtools.DbgTargetBus::new()
  let t = bus.open_target()
  assert_true(
    bus.cache_script(t, "host-1", "file:///app.js", "const msg = \"hi\\n\";\n"),
  )

  let reply = bus.try_answer_script_source_line(
    t, "{\"id\":42,\"method\":\"Debugger.getScriptSource\",\"params\":{\"scriptId\":\"host-1\"}}",
  )
  match reply {
    None => fail("expected cached Debugger.getScriptSource reply")
    Some(text) => {
      assert_true(text.contains("\"id\":42"), msg=text)
      assert_true(text.contains("\"scriptSource\":"), msg=text)
      assert_true(text.contains("const msg ="), msg=text)
    }
  }
  assert_eq(
    bus.try_answer_script_source_line(
      t, "{\"id\":43,\"method\":\"Debugger.getScriptSource\",\"params\":{\"scriptId\":\"missing\"}}",
    ),
    None,
  )
  assert_eq(
    bus.try_answer_script_source_line(
      t, "{\"id\":44,\"method\":\"Debugger.pause\",\"params\":{}}",
    ),
    None,
  )
}
