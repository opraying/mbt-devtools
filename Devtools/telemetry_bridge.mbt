///|
/// Unified Telemetry & Diagnostics bridge connecting `@UiHost.UiHostSession`,
/// `@Fabric.WorkMeter`, `@reactive.Graph` / `@reactive.CausalRing`, and
/// `@HostTesting` craft-audit / layout-parity reports to DevTools `ProtocolStats`
/// and `Diagnostics` (`ExportMetrics`, `HostJournal`, `RuntimeConfiguration`).

///|
pub type LayoutParityDiff = @HostTesting.LayoutCacheDiff

///|
/// Point-in-time snapshot of UiHostSession, Fabric WorkMeter, Reactive Graph /
/// CausalRing, and UI craft audit + layout parity telemetry.
#derive(Eq, Debug)
pub(all) struct UiHostTelemetrySnapshot {
  frame : Int64
  node_count : Int32
  layout_pass_count : Int32
  stale_events_rejected : Int64
  recycle_pool_hits : Int64
  recycle_pool_misses : Int64
  recycle_pool_size : Int32
  frame_style_us : Int64
  frame_layout_us : Int64
  frame_commit_us : Int64
  frame_total_us : Int64
  frame_avg_layout_us : Double
  has_work_meter : Bool
  work_segs : Int64
  work_effects : Int64
  work_layout_passes : Int64
  work_rebuild_frames : Int64
  work_repaint_frames : Int64
  work_visual_only_frames : Int64
  work_quiet_frames : Int64
  work_list_reconciles : Int64
  work_reentered : Int64
  has_reactive : Bool
  reactive_active_nodes : Int32
  reactive_evaluations : Int64
  reactive_cache_hits : Int64
  reactive_dirtyings : Int64
  reactive_cleanings : Int64
  reactive_projection_prunes : Int64
  reactive_disposals : Int64
  reactive_untracked_reads : Int32
  has_causal : Bool
  causal_entries : Int32
  causal_total_recorded : Int64
  audit_faults : Int32
  scroll_faults : Int32
  unseen_press : Int32
  unnamed_press : Int32
  contrast_faults : Int32
  unasked_faults : Int32
  focus_visible_faults : Int32
  sizes_steady_faults : Int32
  parity_diffs : Int32
}

///|
pub impl Show for UiHostTelemetrySnapshot with fn output(self, logger) {
  logger.write_string(
    "UiHostTelemetrySnapshot(frame=\{self.frame}, nodes=\{self.node_count}, layout_passes=\{self.layout_pass_count}, stale=\{self.stale_events_rejected}, audit_faults=\{self.audit_faults}, contrast=\{self.contrast_faults}, unasked=\{self.unasked_faults}, focus_visible=\{self.focus_visible_faults}, sizes_steady=\{self.sizes_steady_faults}, parity_diffs=\{self.parity_diffs})",
  )
}

///|
pub fn[Node] collect_ui_host_telemetry(
  kernel : @UiHost.UiHostSession[Node],
  frame~ : Int64 = 0L,
  work_meter? : @fabric.WorkMeter,
  graph? : @reactive.Graph,
  causal? : @reactive.CausalRing,
  audit? : @HostTesting.UiCraftAuditReport,
  contrast_faults~ : Int32 = 0,
  unasked_faults~ : Int32 = 0,
  focus_visible_faults~ : Int32 = 0,
  sizes_steady_faults~ : Int32 = 0,
  parity_diffs~ : Int32 = 0,
) -> UiHostTelemetrySnapshot {
  let pool = kernel.recycle_pool_stats()
  let profiler = kernel.frame_profiler()
  let (style_us, layout_us, commit_us, total_us) = match profiler.latest() {
    Some(s) => (s.style_us, s.layout_us, s.commit_us, s.total_us)
    None => (0L, 0L, 0L, 0L)
  }
  let avg_layout_us = profiler.summary().avg_layout_us

  let (
    has_work_meter,
    work_segs,
    work_effects,
    work_layout_passes,
    work_rebuild_frames,
    work_repaint_frames,
    work_visual_only_frames,
    work_quiet_frames,
    work_list_reconciles,
    work_reentered,
  ) = match work_meter {
    Some(wm) => {
      let ws = wm.snapshot()
      (
        true,
        ws.segs,
        ws.effects,
        ws.layout_passes,
        ws.rebuild_frames,
        ws.repaint_frames,
        ws.visual_only_frames,
        ws.quiet_frames,
        ws.list_reconciles,
        ws.reentered,
      )
    }
    None => (false, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L)
  }

  let (
    has_reactive,
    reactive_active_nodes,
    reactive_evaluations,
    reactive_cache_hits,
    reactive_dirtyings,
    reactive_cleanings,
    reactive_projection_prunes,
    reactive_disposals,
    reactive_untracked_reads,
  ) = match graph {
    Some(g) => {
      let st = g.stats()
      (
        true,
        st.active_nodes,
        st.evaluations,
        st.cache_hits,
        st.dirtyings,
        st.cleanings,
        st.projection_prunes,
        st.disposals,
        g.untracked_read_count(),
      )
    }
    None => (false, 0, 0L, 0L, 0L, 0L, 0L, 0L, 0)
  }

  let (has_causal, causal_entries, causal_total_recorded) = match causal {
    Some(c) => (true, c.len(), c.total_recorded())
    None =>
      match graph {
        Some(g) => {
          let c = g.causal_ring()
          if c.is_enabled() || c.len() > 0 {
            (true, c.len(), c.total_recorded())
          } else {
            (false, 0, 0L)
          }
        }
        None => (false, 0, 0L)
      }
  }

  let (audit_faults, scroll_faults, unseen_press, unnamed_press) = match audit {
    Some(rep) =>
      (
        rep.fault_count(),
        rep.scroll_faults.length(),
        rep.unseen_press_faults.length(),
        rep.unnamed_press_faults.length(),
      )
    None => (0, 0, 0, 0)
  }

  {
    frame,
    node_count: kernel.node_count(),
    layout_pass_count: kernel.layout_pass_count(),
    stale_events_rejected: kernel.stale_event_rejected_count(),
    recycle_pool_hits: pool.hits,
    recycle_pool_misses: pool.misses,
    recycle_pool_size: pool.pooled,
    frame_style_us: style_us,
    frame_layout_us: layout_us,
    frame_commit_us: commit_us,
    frame_total_us: total_us,
    frame_avg_layout_us: avg_layout_us,
    has_work_meter,
    work_segs,
    work_effects,
    work_layout_passes,
    work_rebuild_frames,
    work_repaint_frames,
    work_visual_only_frames,
    work_quiet_frames,
    work_list_reconciles,
    work_reentered,
    has_reactive,
    reactive_active_nodes,
    reactive_evaluations,
    reactive_cache_hits,
    reactive_dirtyings,
    reactive_cleanings,
    reactive_projection_prunes,
    reactive_disposals,
    reactive_untracked_reads,
    has_causal,
    causal_entries,
    causal_total_recorded,
    audit_faults,
    scroll_faults,
    unseen_press,
    unnamed_press,
    contrast_faults,
    unasked_faults,
    focus_visible_faults,
    sizes_steady_faults,
    parity_diffs,
  }
}

///|
pub fn telemetry_snapshot_json_value(snap : UiHostTelemetrySnapshot) -> Json {
  let obj : Map[String, Json] = Map([])
  obj["frame"] = Json::number(snap.frame.to_double())
  obj["nodeCount"] = Json::number(snap.node_count.to_double())
  obj["layoutPassCount"] = Json::number(snap.layout_pass_count.to_double())
  obj["staleEventsRejected"] = Json::number(
    snap.stale_events_rejected.to_double(),
  )

  let pool_obj : Map[String, Json] = Map([])
  pool_obj["hits"] = Json::number(snap.recycle_pool_hits.to_double())
  pool_obj["misses"] = Json::number(snap.recycle_pool_misses.to_double())
  pool_obj["size"] = Json::number(snap.recycle_pool_size.to_double())
  obj["recyclePool"] = Json::object(pool_obj)

  let prof_obj : Map[String, Json] = Map([])
  prof_obj["styleUs"] = Json::number(snap.frame_style_us.to_double())
  prof_obj["layoutUs"] = Json::number(snap.frame_layout_us.to_double())
  prof_obj["commitUs"] = Json::number(snap.frame_commit_us.to_double())
  prof_obj["totalUs"] = Json::number(snap.frame_total_us.to_double())
  prof_obj["avgLayoutUs"] = Json::number(snap.frame_avg_layout_us)
  obj["frameProfiler"] = Json::object(prof_obj)

  if snap.has_work_meter {
    let wm_obj : Map[String, Json] = Map([])
    wm_obj["segs"] = Json::number(snap.work_segs.to_double())
    wm_obj["effects"] = Json::number(snap.work_effects.to_double())
    wm_obj["layoutPasses"] = Json::number(snap.work_layout_passes.to_double())
    wm_obj["rebuildFrames"] = Json::number(snap.work_rebuild_frames.to_double())
    wm_obj["repaintFrames"] = Json::number(snap.work_repaint_frames.to_double())
    wm_obj["visualOnlyFrames"] = Json::number(
      snap.work_visual_only_frames.to_double(),
    )
    wm_obj["quietFrames"] = Json::number(snap.work_quiet_frames.to_double())
    wm_obj["listReconciles"] = Json::number(
      snap.work_list_reconciles.to_double(),
    )
    wm_obj["reentered"] = Json::number(snap.work_reentered.to_double())
    obj["workMeter"] = Json::object(wm_obj)
  }

  if snap.has_reactive {
    let r_obj : Map[String, Json] = Map([])
    r_obj["activeNodes"] = Json::number(snap.reactive_active_nodes.to_double())
    r_obj["evaluations"] = Json::number(snap.reactive_evaluations.to_double())
    r_obj["cacheHits"] = Json::number(snap.reactive_cache_hits.to_double())
    r_obj["dirtyings"] = Json::number(snap.reactive_dirtyings.to_double())
    r_obj["cleanings"] = Json::number(snap.reactive_cleanings.to_double())
    r_obj["projectionPrunes"] = Json::number(
      snap.reactive_projection_prunes.to_double(),
    )
    r_obj["disposals"] = Json::number(snap.reactive_disposals.to_double())
    r_obj["untrackedReads"] = Json::number(
      snap.reactive_untracked_reads.to_double(),
    )
    obj["reactive"] = Json::object(r_obj)
  }

  if snap.has_causal {
    let c_obj : Map[String, Json] = Map([])
    c_obj["entries"] = Json::number(snap.causal_entries.to_double())
    c_obj["totalRecorded"] = Json::number(
      snap.causal_total_recorded.to_double(),
    )
    obj["causal"] = Json::object(c_obj)
  }

  let audit_obj : Map[String, Json] = Map([])
  audit_obj["auditFaults"] = Json::number(snap.audit_faults.to_double())
  audit_obj["scrollFaults"] = Json::number(snap.scroll_faults.to_double())
  audit_obj["unseenPress"] = Json::number(snap.unseen_press.to_double())
  audit_obj["unnamedPress"] = Json::number(snap.unnamed_press.to_double())
  audit_obj["contrastFaults"] = Json::number(snap.contrast_faults.to_double())
  audit_obj["unaskedFaults"] = Json::number(snap.unasked_faults.to_double())
  audit_obj["focusVisibleFaults"] = Json::number(
    snap.focus_visible_faults.to_double(),
  )
  audit_obj["sizesSteadyFaults"] = Json::number(
    snap.sizes_steady_faults.to_double(),
  )
  audit_obj["parityDiffs"] = Json::number(snap.parity_diffs.to_double())
  obj["audit"] = Json::object(audit_obj)

  Json::object(obj)
}

///|
pub fn telemetry_snapshot_json(snap : UiHostTelemetrySnapshot) -> String {
  telemetry_snapshot_json_value(snap).stringify()
}

///|
/// Push telemetry metrics from `snap` into DevTools `ProtocolStats`.
pub fn publish_telemetry_to_protocol(
  snap : UiHostTelemetrySnapshot,
  tape_len~ : Int32 = 0,
  paused~ : Bool = false,
) -> Unit {
  protocol_stats_set_entry("nodes", snap.node_count.to_string())
  protocol_stats_set_entry("layout_passes", snap.layout_pass_count.to_string())
  protocol_stats_set_entry(
    "stale_events_rejected",
    snap.stale_events_rejected.to_string(),
  )
  protocol_stats_set_entry("recycle.hits", snap.recycle_pool_hits.to_string())
  protocol_stats_set_entry(
    "recycle.misses",
    snap.recycle_pool_misses.to_string(),
  )
  protocol_stats_set_entry("recycle.size", snap.recycle_pool_size.to_string())
  protocol_stats_set_entry("frame.layout_us", snap.frame_layout_us.to_string())
  protocol_stats_set_entry("frame.total_us", snap.frame_total_us.to_string())
  protocol_stats_set_entry("audit.faults", snap.audit_faults.to_string())
  protocol_stats_set_entry("audit.scroll", snap.scroll_faults.to_string())
  protocol_stats_set_entry("audit.unseen_press", snap.unseen_press.to_string())
  protocol_stats_set_entry(
    "audit.unnamed_press",
    snap.unnamed_press.to_string(),
  )
  protocol_stats_set_entry("audit.contrast", snap.contrast_faults.to_string())
  protocol_stats_set_entry("audit.unasked", snap.unasked_faults.to_string())
  protocol_stats_set_entry(
    "audit.focus_visible",
    snap.focus_visible_faults.to_string(),
  )
  protocol_stats_set_entry(
    "audit.sizes_steady",
    snap.sizes_steady_faults.to_string(),
  )
  protocol_stats_set_entry("audit.parity_diffs", snap.parity_diffs.to_string())
  if snap.has_work_meter {
    protocol_stats_set_entry("fabric.segs", snap.work_segs.to_string())
    protocol_stats_set_entry("fabric.effects", snap.work_effects.to_string())
    protocol_stats_set_entry(
      "fabric.layout_passes",
      snap.work_layout_passes.to_string(),
    )
    protocol_stats_set_entry(
      "fabric.quiet_frames",
      snap.work_quiet_frames.to_string(),
    )
    protocol_stats_set_entry(
      "fabric.visual_only_frames",
      snap.work_visual_only_frames.to_string(),
    )
    protocol_stats_set_entry(
      "fabric.list_reconciles",
      snap.work_list_reconciles.to_string(),
    )
  }
  if snap.has_reactive {
    protocol_stats_set_entry(
      "reactive.active_nodes",
      snap.reactive_active_nodes.to_string(),
    )
    protocol_stats_set_entry(
      "reactive.evaluations",
      snap.reactive_evaluations.to_string(),
    )
    protocol_stats_set_entry(
      "reactive.cache_hits",
      snap.reactive_cache_hits.to_string(),
    )
    protocol_stats_set_entry(
      "reactive.untracked_reads",
      snap.reactive_untracked_reads.to_string(),
    )
  }
  if snap.has_causal {
    protocol_stats_set_entry("causal.entries", snap.causal_entries.to_string())
  }
  protocol_stats_note_frame(snap.frame.to_int(), snap.node_count)
  protocol_stats_sync_tape(tape_len, paused)
}

///|
/// Live `Diagnostics` implementation over a `UiHostDevtools` session serving
/// `ExportMetrics`, `HostJournal`, and `RuntimeConfiguration`.
pub(all) struct UiHostDiagnostics {
  app_id : String
  app_name : String
  platform : String
  target : String
  mut latest_snapshot : UiHostTelemetrySnapshot
  mut latest_audit : @HostTesting.UiCraftAuditReport?
  mut latest_contrast_faults : Array[@HostTesting.ContrastFault]
  mut latest_unasked_faults : Array[@HostTesting.UiCraftFault]
  mut latest_focus_visible_faults : Array[@HostTesting.UiCraftFault]
  mut latest_sizes_faults : Array[@HostTesting.SizesFault]
  mut latest_parity_diffs : Array[@HostTesting.LayoutCacheDiff]
  mut graph : @reactive.Graph?
  mut causal : @reactive.CausalRing?
  mut untracked_violations : Array[String]
  mut metric_entries : Array[(String, String)]
  mut journal_entries : Array[(String, String)]
  mut config_entries : Array[(String, String)]
  mut active : Bool
}

///|
pub fn UiHostDiagnostics::new(
  app_id~ : String,
  app_name~ : String,
  platform~ : String,
  target~ : String,
  initial_snapshot : UiHostTelemetrySnapshot,
  graph~ : @reactive.Graph? = None,
  causal~ : @reactive.CausalRing? = None,
) -> UiHostDiagnostics {
  {
    app_id,
    app_name,
    platform,
    target,
    latest_snapshot: initial_snapshot,
    latest_audit: None,
    latest_contrast_faults: [],
    latest_unasked_faults: [],
    latest_focus_visible_faults: [],
    latest_sizes_faults: [],
    latest_parity_diffs: [],
    graph,
    causal,
    untracked_violations: [],
    metric_entries: [],
    journal_entries: [],
    config_entries: [],
    active: true,
  }
}

///|
fn upsert_redacted_pair(
  entries : Array[(String, String)],
  key : String,
  value : String,
) -> Unit {
  let safe = redact_sensitive_value(key, @reactive.Redacted::new(value))
  for i in 0..<entries.length() {
    if entries[i].0 == key {
      entries[i] = (key, safe)
      return
    }
  }
  entries.push((key, safe))
}

///|
/// Record or update a metric attribute for `ExportMetrics` (automatically
/// scrubbing sensitive keys to `"[redacted]"` via `@reactive.Redacted`).
pub fn UiHostDiagnostics::set_metric_entry(
  self : UiHostDiagnostics,
  key : String,
  value : String,
) -> Unit {
  upsert_redacted_pair(self.metric_entries, key, value)
}

///|
/// Append a journal attribute for `HostJournal` (automatically scrubbing
/// sensitive keys to `"[redacted]"` via `@reactive.Redacted`).
pub fn UiHostDiagnostics::record_journal_entry(
  self : UiHostDiagnostics,
  key : String,
  value : String,
) -> Unit {
  let safe = redact_sensitive_value(key, @reactive.Redacted::new(value))
  self.journal_entries.push((key, safe))
}

///|
/// Record or update a configuration attribute for `RuntimeConfiguration`
/// (automatically scrubbing sensitive keys to `"[redacted]"` via
/// `@reactive.Redacted`).
pub fn UiHostDiagnostics::set_config_entry(
  self : UiHostDiagnostics,
  key : String,
  value : String,
) -> Unit {
  upsert_redacted_pair(self.config_entries, key, value)
}

///|
pub fn UiHostDiagnostics::record_untracked_violation(
  self : UiHostDiagnostics,
  detail : String,
) -> Unit {
  self.untracked_violations.push(detail)
}

///|
pub fn UiHostDiagnostics::sync_graph_violations(
  self : UiHostDiagnostics,
) -> Unit {
  match self.graph {
    Some(g) => {
      let reads = g.take_untracked_reads()
      for r in reads {
        self.untracked_violations.push("node#\{r.node_id}(\{r.kind})")
      }
    }
    None => ()
  }
}

///|
fn parse_json_or_null(raw : String) -> Json {
  @json.parse(raw) catch {
    _ => Json::string(raw)
  }
}

///|
pub impl Diagnostics for UiHostDiagnostics with fn snapshot(self, query) {
  if !self.active {
    return Err("diagnostics retired")
  }
  self.sync_graph_violations()
  match query {
    ExportMetrics => {
      let obj : Map[String, Json] = Map([])
      obj["telemetry"] = telemetry_snapshot_json_value(self.latest_snapshot)
      match self.graph {
        Some(g) =>
          obj["reactiveStats"] = parse_json_or_null(reactive_stats_json(g))
        None => ()
      }
      obj["attributes"] = redact_pairs_json(self.metric_entries)
      Ok(Json::object(obj).stringify())
    }
    HostJournal => {
      let obj : Map[String, Json] = Map([])
      match self.latest_audit {
        Some(rep) => {
          let faults_arr : Array[Json] = []
          for f in rep.faults {
            let f_obj : Map[String, Json] = Map([])
            f_obj["kind"] = Json::string("\{f.kind}")
            f_obj["nodeId"] = Json::number(f.node_id.to_double())
            f_obj["testid"] = Json::string(f.testid)
            f_obj["detail"] = Json::string(f.detail)
            faults_arr.push(Json::object(f_obj))
          }
          let audit_obj : Map[String, Json] = Map([])
          audit_obj["summary"] = Json::string(rep.format_summary())
          audit_obj["faultCount"] = Json::number(rep.fault_count().to_double())
          audit_obj["faults"] = Json::array(faults_arr)
          obj["audit"] = Json::object(audit_obj)
        }
        None => obj["audit"] = Json::null()
      }
      let contrast_arr : Array[Json] = []
      for c in self.latest_contrast_faults {
        let c_obj : Map[String, Json] = Map([])
        c_obj["nodeId"] = Json::number(c.node_id.to_double())
        c_obj["label"] = Json::string(c.label)
        c_obj["testid"] = Json::string(c.testid)
        c_obj["x"] = Json::number(c.x)
        c_obj["y"] = Json::number(c.y)
        c_obj["ratio"] = Json::number(c.ratio)
        contrast_arr.push(Json::object(c_obj))
      }
      obj["contrastFaults"] = Json::array(contrast_arr)
      let unasked_arr : Array[Json] = []
      for u in self.latest_unasked_faults {
        let u_obj : Map[String, Json] = Map([])
        u_obj["kind"] = Json::string("\{u.kind}")
        u_obj["nodeId"] = Json::number(u.node_id.to_double())
        u_obj["testid"] = Json::string(u.testid)
        u_obj["detail"] = Json::string(u.detail)
        unasked_arr.push(Json::object(u_obj))
      }
      obj["unaskedFaults"] = Json::array(unasked_arr)
      let focus_arr : Array[Json] = []
      for fv in self.latest_focus_visible_faults {
        let fv_obj : Map[String, Json] = Map([])
        fv_obj["kind"] = Json::string("\{fv.kind}")
        fv_obj["nodeId"] = Json::number(fv.node_id.to_double())
        fv_obj["testid"] = Json::string(fv.testid)
        fv_obj["detail"] = Json::string(fv.detail)
        focus_arr.push(Json::object(fv_obj))
      }
      obj["focusVisibleFaults"] = Json::array(focus_arr)
      let sizes_arr : Array[Json] = []
      for sf in self.latest_sizes_faults {
        let sf_obj : Map[String, Json] = Map([])
        sf_obj["kind"] = Json::string("\{sf.kind}")
        sf_obj["axis"] = Json::string("\{sf.axis}")
        sf_obj["nodeId"] = Json::number(sf.node_id.to_double())
        sf_obj["testid"] = Json::string(sf.testid)
        sf_obj["prevVal"] = Json::number(sf.prev_val)
        sf_obj["currVal"] = Json::number(sf.curr_val)
        sf_obj["dtMs"] = Json::number(sf.dt_ms)
        sf_obj["detail"] = Json::string(sf.detail)
        sizes_arr.push(Json::object(sf_obj))
      }
      obj["sizesSteadyFaults"] = Json::array(sizes_arr)
      let diffs_arr : Array[Json] = []
      for d in self.latest_parity_diffs {
        let d_obj : Map[String, Json] = Map([])
        d_obj["nodeId"] = Json::number(d.node_id.to_double())
        d_obj["testid"] = Json::string(d.testid)
        d_obj["detail"] = Json::string(d.detail)
        diffs_arr.push(Json::object(d_obj))
      }
      obj["parityDiffs"] = Json::array(diffs_arr)
      let causal_ring : @reactive.CausalRing? = match self.causal {
        Some(c) => Some(c)
        None =>
          match self.graph {
            Some(g) => Some(g.causal_ring())
            None => None
          }
      }
      match causal_ring {
        Some(c) =>
          obj["causal"] = redact_json_value(
            "",
            parse_json_or_null(reactive_causal_json(c)),
          )
        None => obj["causal"] = Json::null()
      }
      obj["readGuard"] = parse_json_or_null(
        reactive_read_guard_json(self.untracked_violations),
      )
      obj["attributes"] = redact_pairs_json(self.journal_entries)
      Ok(Json::object(obj).stringify())
    }
    RuntimeConfiguration => {
      let obj : Map[String, Json] = Map([])
      obj["appId"] = Json::string(self.app_id)
      obj["appName"] = Json::string(self.app_name)
      obj["platform"] = Json::string(self.platform)
      obj["target"] = Json::string(self.target)
      obj["hasGraph"] = Json::boolean(self.graph is Some(_))
      obj["hasCausal"] = Json::boolean(self.causal is Some(_))
      obj["active"] = Json::boolean(self.active)
      obj["attributes"] = redact_pairs_json(self.config_entries)
      Ok(Json::object(obj).stringify())
    }
  }
}

///|
pub impl Diagnostics for UiHostDiagnostics with fn publish_frame(
  self,
  _nodes,
  _content_dirty,
) {
  if !self.active {
    return Err("diagnostics retired")
  }
  Ok(())
}

///|
pub impl Diagnostics for UiHostDiagnostics with fn service(self) {
  Ok(self.active)
}
