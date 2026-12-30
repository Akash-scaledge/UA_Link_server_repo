
`ifndef UALINK_UPLI_COMPLETER_ACTIVE_COMMON_SV
`define UALINK_UPLI_COMPLETER_ACTIVE_COMMON_SV

typedef class ualink_upli_completer_driver;
`define COMP_DRV_CB driver_mp.upli_completer_drv_cb

class ualink_upli_completer_active_common #(
    type DRIVER_MP = virtual ualink_upli_completer_interface.upli_comp_drv_mp,
    type MONITOR_MP = virtual ualink_upli_completer_interface.upli_comp_mon_mp)
    extends ualink_upli_completer_common #(MONITOR_MP);

  // Driver modport for completer.
  protected DRIVER_MP driver_mp;

  // ualink_upli_compnator_driver driver handle.
  ualink_upli_completer_driver driver;

  // [p2p] responses waiting to be driven, per port
  ualink_upli_completer_transaction wr_rsp_q[4][$];
  ualink_upli_completer_transaction rd_rsp_q[4][$];

  // [credit-ret] one entry per Request / OrigData beat received, per port:
  //              its Pool bit and VC (credit_ret_entry). Given back by drive_*_credits().
  int req_credit_ret_q[`UPLI_MAX_REQ_CREDIT_VLD_WIDTH][$];
  int orig_data_credit_ret_q[`UPLI_MAX_ORIG_DATA_CREDIT_VLD_WIDTH][$];
  extern virtual task track_consumed_credits();
  // [p2p] collects each Request + its OrigData beats; builds auto responses
  extern virtual task collect_requests();
  extern virtual function void finish_request(ualink_upli_completer_transaction t);
  extern virtual function void make_response(ualink_upli_completer_transaction t);
  // [ports] 0 and an error when a response is for a port that the station does not have
  extern virtual function bit has_port(bit [1:0] port, int unsigned tag);
  // [ports] 1 = a response of this port can start now; its credits are taken
  extern virtual function bit start_wr_rsp(int unsigned p, output bit [3:0] beat_pool);
  extern virtual function bit start_rd_rsp(int unsigned p, output bit [3:0] beat_pool);
  // [ports] all signals of the RdRsp channel, for one cycle: beat b of r
  extern virtual task drive_rd_rsp_beat(ualink_upli_completer_transaction r, int unsigned b, bit pool);
  // [spec-fix] takes the credits for the n beats of one response, if there are enough
  extern virtual function bit take_rsp_credits(bit is_rd, bit [1:0] port, bit [1:0] vc, int n,
                                               bit prefer_pool, output bit [3:0] beat_pool);

  /**
   * CONSTRCTUR: Create a new ualink_upli_completer_active_common class instance.
   *
   * @param cfg ualink_upli_config config class handle
   * @param reporter uvm_report_object class handle
   */
  extern function new (ualink_upli_config cfg, uvm_report_object reporter);

  /**
   * start to start all the process
   */
  extern virtual task start();

  // [hndshk] UPLI Connection Handshake (spec 4.3), Completer side
  extern virtual task interface_connection_handshake();

  /**
   * async_init_signals to reset all the signals asyncronusly when reset asserted.
   */
  extern virtual task async_init_signals();

  /**
   * initialize_signals to initalize signals to there default values syncronus to UPLI_CLK.
   */
  extern virtual task initialize_signals();

  /**
   * update_on_reset to reset variables of this class when reset asserted.
   */
  extern virtual task update_on_reset();

  /**
   * drive_xact to Get and drive ualink_upli_transaction packets.
   *
   * @param xact handle for ualink_upli_transaction.
   */
  extern virtual function drive_xact(ualink_upli_transaction xact);

  /**
   * drive_req_channel to drive write response channel signals
   */
  extern virtual task drive_wr_rsp_channel();

  /**
   * drive_comp_data_channel to drive read response channel signals
   */
  extern virtual task drive_rd_rsp_channel();

  /**
   * drive_wr_rsp_credits to drive request channel credit signals
   */
  extern virtual task drive_req_credits();

  /**
   * drive_rd_rsp_credits to drive orignator data channel credit signals
   */
  extern virtual task drive_orig_data_credits();

  /**
   * set_interface to set all the virtual interfaces.
   */
  extern virtual function set_interface(virtual ualink_upli_completer_interface comp_vif);

  // [parity] drive one cycle of a credit bus together with its two parity signals
  extern virtual task drive_req_credit_bus(bit [3:0] vld, bit [3:0] pool, bit [1:0] vc[4], bit [1:0] num[4]);
  extern virtual task drive_orig_data_credit_bus(bit [3:0] vld, bit [3:0] pool, bit [1:0] vc[4], bit [1:0] num[4]);

  // [callback]
  extern virtual function void cb_parity(upli_parity_e sig, ref bit invert);
  extern virtual function void cb_credit(upli_credit_ch_e ch, ref bit [3:0] vld, ref bit [3:0] pool,
                                         ref bit [1:0] vc[4], ref bit [1:0] num[4]);

endclass: ualink_upli_completer_active_common

// ==================================================================
function void ualink_upli_completer_active_common::cb_parity(upli_parity_e sig, ref bit invert);
  driver.cb_pre_parity(sig, invert);
endfunction: cb_parity

// ==================================================================
function void ualink_upli_completer_active_common::cb_credit(upli_credit_ch_e ch, ref bit [3:0] vld, ref bit [3:0] pool,
                                                              ref bit [1:0] vc[4], ref bit [1:0] num[4]);
  ualink_upli_credit_beat credit = new();
  credit.vld  = vld;
  credit.pool = pool;
  credit.vc   = vc;
  credit.num  = num;
  driver.cb_pre_credit(ch, credit);
  vld  = credit.vld;
  pool = credit.pool;
  vc   = credit.vc;
  num  = credit.num;
endfunction: cb_credit

// ==================================================================
function ualink_upli_completer_active_common::new (ualink_upli_config cfg, uvm_report_object reporter);
  super.new(cfg, reporter);
endfunction : new

// ==================================================================
function ualink_upli_completer_active_common::set_interface(virtual ualink_upli_completer_interface comp_vif);
  super.set_interface(comp_vif);
  driver_mp = comp_vif.upli_comp_drv_mp;
endfunction: set_interface

// ==================================================================
task ualink_upli_completer_active_common::start();

  super.start();

  fork
    interface_connection_handshake();
    collect_requests();   // [p2p]
    track_consumed_credits();   // [credit-ret]

    drive_wr_rsp_channel();
    drive_rd_rsp_channel();
    drive_req_credits();
    drive_orig_data_credits();
  join_none

  wait fork;
endtask: start

// ==================================================================
task ualink_upli_completer_active_common::async_init_signals();
  // [hndshk] async_init: inactive values while reset is asserted (spec 4.1)
  `COMP_DRV_CB.comp_clk_req               <= 1'b0;
  `COMP_DRV_CB.comp_clk_ack               <= 1'b0;
  `COMP_DRV_CB.req_credit_vld             <= '0;
  `COMP_DRV_CB.req_credit_init_done       <= '0;
  `COMP_DRV_CB.orig_data_credit_vld       <= '0;
  `COMP_DRV_CB.orig_data_credit_init_done <= '0;
  `COMP_DRV_CB.wr_rsp_vld                 <= 1'b0;
  `COMP_DRV_CB.rd_rsp_vld                 <= 1'b0;
  `COMP_DRV_CB.wr_rsp_auth_tag            <= '0;   // [spec-fix] 0 whenever *Vld is 0
  `COMP_DRV_CB.rd_rsp_auth_tag            <= '0;
  // [parity] even parity of the inactive *Vld / *CreditVld, checked every cycle
  `COMP_DRV_CB.wr_rsp_vld_parity           <= 1'b0;
  `COMP_DRV_CB.rd_rsp_vld_parity           <= 1'b0;
  `COMP_DRV_CB.req_credit_vld_parity       <= 1'b0;
  `COMP_DRV_CB.orig_data_credit_vld_parity <= 1'b0;
endtask: async_init_signals

// ==================================================================
task ualink_upli_completer_active_common::initialize_signals();

endtask: initialize_signals

// ==================================================================
task ualink_upli_completer_active_common::update_on_reset();
  // [credit-ret] clear credit counters (was missing) and pending credit returns
  super.update_on_reset();
  foreach (wr_rsp_q[p]) wr_rsp_q[p].delete();
  foreach (rd_rsp_q[p]) rd_rsp_q[p].delete();
  foreach (req_credit_ret_q[i])       req_credit_ret_q[i].delete();
  foreach (orig_data_credit_ret_q[i]) orig_data_credit_ret_q[i].delete();
endtask: update_on_reset

// ==================================================================
function ualink_upli_completer_active_common::drive_xact(ualink_upli_transaction xact);
  // [p2p] responses handed in by a sequence (e.g. a TL forwarding its peer's response)
  ualink_upli_completer_transaction t;
  if (!$cast(t, xact)) return 0;
  if (!driver.cb_pre_queue(t)) return 1;   // [callback]
  if (t.wr_rsp_vld && has_port(t.wr_rsp_port_id, t.wr_rsp_tag)) wr_rsp_q[t.wr_rsp_port_id].push_back(t);
  if (t.rd_rsp_vld && has_port(t.rd_rsp_port_id, t.rd_rsp_tag)) rd_rsp_q[t.rd_rsp_port_id].push_back(t);
  return 1;
endfunction: drive_xact


// ==================================================================
function bit ualink_upli_completer_active_common::has_port(bit [1:0] port, int unsigned tag);
  if (port < cfg.num_ports()) return 1;
  `uvm_error("UPLI_PORT", $sformatf("%s: response Tag=0x%0h for port %0d dropped, this station has %0d port(s)",
                                    driver.get_full_name(), tag, port, cfg.num_ports()))
  return 0;
endfunction: has_port

// ==================================================================
function bit ualink_upli_completer_active_common::start_wr_rsp(int unsigned p, output bit [3:0] beat_pool);
  beat_pool = '0;
  if (wr_rsp_q[p].size() == 0) return 0;
  if (!credit_init_ok(upli_wr_rsp_channel_credit_init_complete, p)) return 0;   // [credit-init]
  return take_rsp_credits(0, p, wr_rsp_q[p][0].wr_rsp_vc, 1, wr_rsp_q[p][0].wr_rsp_pool, beat_pool);   // [spec-fix]
endfunction: start_wr_rsp

// ==================================================================
function bit ualink_upli_completer_active_common::start_rd_rsp(int unsigned p, output bit [3:0] beat_pool);
  beat_pool = '0;
  if (rd_rsp_q[p].size() == 0) return 0;
  if (rd_rsp_q[p][0].rd_rsp_data.size() == 0) rd_rsp_q[p][0].rd_rsp_data = new[1];
  if (!credit_init_ok(upli_rd_rsp_channel_credit_init_complete, p)) return 0;   // [credit-init]
  return take_rsp_credits(1, p, rd_rsp_q[p][0].rd_rsp_vc, rd_rsp_q[p][0].rd_rsp_data.size(),
                          rd_rsp_q[p][0].rd_rsp_pool, beat_pool);   // [spec-fix]
endfunction: start_rd_rsp

// ==================================================================
task ualink_upli_completer_active_common::drive_wr_rsp_channel();
  // [p2p] drive queued Write Responses, one WrRsp credit each
  // [spec-fix] a Pool or a VC credit; WrRspPool says which one was used
  // [ports] The ports take turns, 0, 1, 2, 3, 0, .. The first response sets the port that
  // starts (spec 2.5). The RdRsp channel has turns of its own.
  ualink_upli_completer_transaction r;
  bit [3:0]    beat_pool;
  bit          turns_set = 0;
  int unsigned p         = 0;
  wait (is_orig_if_handshake_done && is_comp_if_handshake_done);
  forever begin
    if (drop_mode) foreach (wr_rsp_q[i]) wr_rsp_q[i].delete();   // [parity] Drop Mode: nothing more is sent
    r = null;
    if (turns_set) begin
      if (start_wr_rsp(p, beat_pool)) r = wr_rsp_q[p].pop_front();
    end
    else
      for (int i = 0; i < cfg.num_ports() && r == null; i++)
        if (start_wr_rsp(i, beat_pool)) begin
          p         = i;
          turns_set = 1;
          r         = wr_rsp_q[p].pop_front();
        end
    if (r != null) begin
      driver.cb_pre_drive(r);   // [callback]
      `COMP_DRV_CB.wr_rsp_port_id         <= r.wr_rsp_port_id;
      `COMP_DRV_CB.wr_rsp_auth_tag        <= cfg.auth_active ? r.wr_rsp_auth_tag : '0;   // [spec-fix]
      `COMP_DRV_CB.wr_rsp_src_phys_acc_id <= r.wr_rsp_src_phys_acc_id;
      `COMP_DRV_CB.wr_rsp_dst_phys_acc_id <= r.wr_rsp_dst_phys_acc_id;
      `COMP_DRV_CB.wr_rsp_tag             <= r.wr_rsp_tag;
      `COMP_DRV_CB.wr_rsp_status          <= r.wr_rsp_status;
      `COMP_DRV_CB.wr_rsp_vc              <= r.wr_rsp_vc;
      `COMP_DRV_CB.wr_rsp_pool            <= beat_pool[0];   // [spec-fix]
      `COMP_DRV_CB.wr_rsp_vld             <= 1'b1;
      `COMP_DRV_CB.wr_rsp_vld_parity      <= 1'b1 ^ parity_inj(UPLI_PAR_WR_RSP_VLD);   // [parity]
      `COMP_DRV_CB.wr_rsp_parity          <= (^{r.wr_rsp_tag, r.wr_rsp_status, r.wr_rsp_src_phys_acc_id,
                                                r.wr_rsp_dst_phys_acc_id, r.wr_rsp_port_id, r.wr_rsp_vc})
                                             ^ parity_inj(UPLI_PAR_WR_RSP);
    end
    else begin
      `COMP_DRV_CB.wr_rsp_vld             <= 1'b0;
      `COMP_DRV_CB.wr_rsp_auth_tag        <= '0;     // [spec-fix]
      `COMP_DRV_CB.wr_rsp_vld_parity      <= 1'b0;   // [parity]
    end
    @(`COMP_DRV_CB);
    if (r != null) begin
      driver.cb_post_drive(r);   // [callback]
      `uvm_info("UPLI_COMP_TX", $sformatf("%s drove WrRsp Tag=0x%0h Status=%0d",
                driver.get_full_name(), r.wr_rsp_tag, r.wr_rsp_status), UVM_LOW)
    end
    p = (p + 1) % cfg.num_ports();
  end
endtask: drive_wr_rsp_channel


// ==================================================================
task ualink_upli_completer_active_common::drive_rd_rsp_channel();
  // [p2p] drive queued Read Responses, one RdRsp credit per beat
  // [spec-fix] Pool or VC credits; RdRspPool of each beat says which one it used
  // [ports] The ports take turns as in drive_wr_rsp_channel(). A port sends one beat per
  // turn, so the bursts of different ports overlap. With one port the beats of a burst are
  // back to back.
  ualink_upli_completer_transaction cur[4], done;   // burst in progress, per port
  int unsigned b[4];                                // its next beat
  bit [3:0]    beat_pool[4];
  bit          turns_set = 0;
  int unsigned p         = 0;
  wait (is_orig_if_handshake_done && is_comp_if_handshake_done);
  forever begin
    if (drop_mode) foreach (rd_rsp_q[i]) rd_rsp_q[i].delete();   // [parity] Drop Mode: nothing more is sent
    done = null;
    if (!turns_set) begin
      for (int i = 0; i < cfg.num_ports() && !turns_set; i++)
        if (start_rd_rsp(i, beat_pool[i])) begin
          p         = i;
          turns_set = 1;
          cur[p]    = rd_rsp_q[p].pop_front();
        end
    end
    else if (cur[p] == null && start_rd_rsp(p, beat_pool[p]))
      cur[p] = rd_rsp_q[p].pop_front();
    if (cur[p] != null) begin
      if (b[p] == 0) driver.cb_pre_drive(cur[p]);   // [callback]
      drive_rd_rsp_beat(cur[p], b[p], beat_pool[p][b[p]]);
      b[p]++;
      if (b[p] >= cur[p].rd_rsp_data.size()) begin
        done   = cur[p];
        cur[p] = null;
        b[p]   = 0;
      end
    end
    else begin
      `COMP_DRV_CB.rd_rsp_vld        <= 1'b0;
      `COMP_DRV_CB.rd_rsp_auth_tag   <= '0;     // [spec-fix]
      `COMP_DRV_CB.rd_rsp_vld_parity <= 1'b0;   // [parity]
      `COMP_DRV_CB.rd_rsp_last       <= 1'b0;
    end
    @(`COMP_DRV_CB);
    if (done != null) begin
      driver.cb_post_drive(done);   // [callback]
      `uvm_info("UPLI_COMP_TX", $sformatf("%s drove RdRsp Tag=0x%0h with %0d data beat(s)",
                driver.get_full_name(), done.rd_rsp_tag, done.rd_rsp_data.size()), UVM_LOW)
    end
    p = (p + 1) % cfg.num_ports();
  end
endtask: drive_rd_rsp_channel

// ==================================================================
task ualink_upli_completer_active_common::drive_rd_rsp_beat(ualink_upli_completer_transaction r, int unsigned b, bit pool);
  int nb = r.rd_rsp_data.size();
  bit [`UPLI_MAX_RD_RSP_DATA_WIDTH-1:0]        data;       // [parity]
  bit [`UPLI_MAX_RD_RSP_DATA_PARITY_WIDTH-1:0] data_par;
  bit [`UPLI_MAX_RD_RSP_NUM_BEATS_WIDTH-1:0]   num_beats;
  bit [`UPLI_MAX_RD_RSP_OFFSET_WIDTH-1:0]      offset;
  bit last, err;
  ualink_upli_data_beat beat;   // [callback]

  data      = r.rd_rsp_data[b];
  num_beats = nb - 1;
  offset    = b;
  last      = (b == nb - 1);
  err       = (r.rd_rsp_data_beat_err != 0) ? r.rd_rsp_data_beat_err[offset] : r.rd_rsp_data_error;   // [parity]
  beat = new();   // [callback]
  beat.is_rd_rsp  = 1;
  beat.index      = b;
  beat.data       = data;
  beat.byte_en    = '1;
  beat.offset     = offset;
  beat.last       = last;
  beat.data_error = err;
  driver.cb_pre_data_beat(r, beat);
  data   = beat.data;
  offset = beat.offset;
  last   = beat.last;
  err    = beat.data_error;
  `COMP_DRV_CB.rd_rsp_port_id         <= r.rd_rsp_port_id;
  `COMP_DRV_CB.rd_rsp_auth_tag        <= cfg.auth_active ? r.rd_rsp_auth_tag : '0;   // [spec-fix]
  `COMP_DRV_CB.rd_rsp_src_phys_acc_id <= r.rd_rsp_src_phys_acc_id;
  `COMP_DRV_CB.rd_rsp_dst_phys_acc_id <= r.rd_rsp_dst_phys_acc_id;
  `COMP_DRV_CB.rd_rsp_tag             <= r.rd_rsp_tag;
  `COMP_DRV_CB.rd_rsp_num_beats       <= num_beats;
  `COMP_DRV_CB.rd_rsp_data            <= data;
  `COMP_DRV_CB.rd_rsp_status          <= r.rd_rsp_status;
  `COMP_DRV_CB.rd_rsp_offset          <= offset;
  `COMP_DRV_CB.rd_rsp_last            <= last;
  `COMP_DRV_CB.rd_rsp_data_error      <= err;
  `COMP_DRV_CB.rd_rsp_vc              <= r.rd_rsp_vc;
  `COMP_DRV_CB.rd_rsp_pool            <= pool;   // [spec-fix]
  `COMP_DRV_CB.rd_rsp_vld             <= 1'b1;
  // [parity] good parity on all 64 bytes, also on poisoned or unread ones
  for (int i = 0; i < `UPLI_MAX_RD_RSP_DATA_PARITY_WIDTH; i++) data_par[i] = ^data[64*i +: 64];
  if (parity_inj(UPLI_PAR_RD_RSP_DATA)) data_par ^= 1 << $urandom_range(`UPLI_MAX_RD_RSP_DATA_PARITY_WIDTH-1);
  `COMP_DRV_CB.rd_rsp_vld_parity      <= 1'b1 ^ parity_inj(UPLI_PAR_RD_RSP_VLD);
  `COMP_DRV_CB.rd_rsp_data_parity     <= data_par;
  `COMP_DRV_CB.rd_rsp_parity          <= (^{r.rd_rsp_tag, r.rd_rsp_status, offset, last, num_beats,
                                            r.rd_rsp_vc, r.rd_rsp_src_phys_acc_id, r.rd_rsp_dst_phys_acc_id,
                                            r.rd_rsp_port_id, err}) ^ parity_inj(UPLI_PAR_RD_RSP);
endtask: drive_rd_rsp_beat

// ==================================================================
// [spec-fix] Spec 2.6: a beat uses a Pool credit (*Pool = 1) or a VC credit of its
// own VC (*Pool = 0), and the receiver may have released only one of the two kinds.
// prefer_pool is the Pool bit of the response: that kind is used first, the other
// kind when it runs out. beat_pool[b] = kind used by beat b, driven as *Pool.
// All n credits are taken, or (return 0) none: the beats of a RdRsp are contiguous, in every
// turn of their port.
function bit ualink_upli_completer_active_common::take_rsp_credits(bit is_rd, bit [1:0] port, bit [1:0] vc, int n,
                                                                   bit prefer_pool, output bit [3:0] beat_pool);
  int have_pool, have_vc, n_first;
  beat_pool = '0;
  have_pool = is_rd ? upli_rd_rsp_channel_credit_pool[port]   : upli_wr_rsp_channel_credit_pool[port];
  have_vc   = is_rd ? upli_rd_rsp_channel_credit_vc[port][vc] : upli_wr_rsp_channel_credit_vc[port][vc];
  if (have_pool + have_vc < n) return 0;
  n_first = prefer_pool ? have_pool : have_vc;      // beats that use the preferred kind
  if (n_first > n) n_first = n;
  for (int b = 0; b < n; b++) begin
    beat_pool[b] = (b < n_first) ? prefer_pool : !prefer_pool;
    if (is_rd) begin
      if (beat_pool[b]) upli_rd_rsp_channel_credit_pool[port]--;
      else              upli_rd_rsp_channel_credit_vc[port][vc]--;
    end
    else begin
      if (beat_pool[b]) upli_wr_rsp_channel_credit_pool[port]--;
      else              upli_wr_rsp_channel_credit_vc[port][vc]--;
    end
  end
  return 1;
endfunction: take_rsp_credits


// ==================================================================
task ualink_upli_completer_active_common::drive_req_credits();
  // [hndshk] Releases cfg.max_number_of_pool_request_cmd_credit[p] Pool credits and
  // [spec-fix] cfg.max_number_of_vc_request_cmd_credit[p][vc] VC credits on every port p of
  // the station, then asserts ReqCreditInitDone of these ports (spec 2.6).
  // [credit-ret] Then gives back one Request credit per Request received, on the
  // same port and as the same Pool/VC credit, up to 4 per port per cycle.
  int init_q[4][$];   // [spec-fix] initial credits still to be released, per port
  bit [`UPLI_MAX_REQ_CREDIT_VLD_WIDTH-1:0]       vld;
  bit [`UPLI_MAX_REQ_CREDIT_VLD_WIDTH-1:0]       pool;
  bit [`UPLI_MAX_REQ_CREDIT_PORT0_VC_WIDTH-1:0]  vc[`UPLI_MAX_REQ_CREDIT_VLD_WIDTH];
  bit [`UPLI_MAX_REQ_CREDIT_PORT0_NUM_WIDTH-1:0] num[`UPLI_MAX_REQ_CREDIT_VLD_WIDTH];

  // Credits only after the Completer->Originator connection (spec 4.3)
  wait (is_comp_if_handshake_done == 1);
  @(`COMP_DRV_CB);

  // [spec-fix] first the Pool credits, then the VC credits of VC 0..3
  for (int p = 0; p < cfg.num_ports(); p++) begin   // [ports]
    repeat (cfg.max_number_of_pool_request_cmd_credit[p]) init_q[p].push_back(credit_ret_entry(1'b1, 2'd0));
    for (int v = 0; v < 2**`UPLI_MAX_REQ_VC_WIDTH; v++)
      repeat (cfg.max_number_of_vc_request_cmd_credit[p][v]) init_q[p].push_back(credit_ret_entry(1'b0, v));
  end
  vld  = '0;                   // [parity] all ports are driven, never X
  pool = '0;
  vc   = '{default: 2'd0};
  num  = '{default: 2'd0};
  while (init_q[0].size() + init_q[1].size() + init_q[2].size() + init_q[3].size() > 0) begin
    for (int p = 0; p < 4; p++)
      next_credit_return(init_q[p], vld[p], pool[p], vc[p], num[p]);   // up to 4 per clock and port
    drive_req_credit_bus(vld, pool, vc, num);
    @(`COMP_DRV_CB);
  end
  vc  = '{default: 2'd0};
  num = '{default: 2'd0};
  drive_req_credit_bus(4'b0000, 4'b0000, vc, num);   // [parity]
  `COMP_DRV_CB.req_credit_init_done <= cfg.port_mask();   // stays high until reset

  if (!cfg.credit_return) return;
  forever begin
    @(`COMP_DRV_CB);
    if (cfg.hold_req_credits) begin   // [credit-stall] nothing is given back now
      vld  = '0;
      pool = '0;
      vc   = '{default: 2'd0};
      num  = '{default: 2'd0};
    end
    else
    for (int p = 0; p < `UPLI_MAX_REQ_CREDIT_VLD_WIDTH; p++)
      next_credit_return(req_credit_ret_q[p], vld[p], pool[p], vc[p], num[p]);
    drive_req_credit_bus(vld, pool, vc, num);   // [parity]
    if (vld != 0)
      `uvm_info("UPLI_CREDIT_RET", $sformatf("%s returns Request credit(s): vld=%b pool=%b port0 num=%0d",
                driver.get_full_name(), vld, pool, num[0] + 1), UVM_HIGH)
  end
endtask: drive_req_credits

// ==================================================================
task ualink_upli_completer_active_common::drive_orig_data_credits();
  // [orig-data] Releases cfg.max_number_of_pool_orig_data_credit[p] Pool credits and
  // [spec-fix] cfg.max_number_of_vc_orig_data_credit[p][vc] VC credits on every port p of
  // the station, then asserts OrigDataCreditInitDone of these ports.
  // [credit-ret] Then gives back one OrigData credit per OrigData beat received,
  // on the same port and as the same Pool/VC credit, up to 4 per port per cycle.
  int init_q[4][$];   // [spec-fix] initial credits still to be released, per port
  bit [`UPLI_MAX_ORIG_DATA_CREDIT_VLD_WIDTH-1:0]       vld;
  bit [`UPLI_MAX_ORIG_DATA_CREDIT_VLD_WIDTH-1:0]       pool;
  bit [`UPLI_MAX_ORIG_DATA_CREDIT_PORT0_VC_WIDTH-1:0]  vc[`UPLI_MAX_ORIG_DATA_CREDIT_VLD_WIDTH];
  bit [`UPLI_MAX_ORIG_DATA_CREDIT_PORT0_NUM_WIDTH-1:0] num[`UPLI_MAX_ORIG_DATA_CREDIT_VLD_WIDTH];

  wait (is_comp_if_handshake_done == 1);
  @(`COMP_DRV_CB);

  // [spec-fix] first the Pool credits, then the VC credits of VC 0..3
  for (int p = 0; p < cfg.num_ports(); p++) begin   // [ports]
    repeat (cfg.max_number_of_pool_orig_data_credit[p]) init_q[p].push_back(credit_ret_entry(1'b1, 2'd0));
    for (int v = 0; v < 2**`UPLI_MAX_REQ_VC_WIDTH; v++)
      repeat (cfg.max_number_of_vc_orig_data_credit[p][v]) init_q[p].push_back(credit_ret_entry(1'b0, v));
  end
  vld  = '0;                   // [parity] all ports are driven, never X
  pool = '0;
  vc   = '{default: 2'd0};
  num  = '{default: 2'd0};
  while (init_q[0].size() + init_q[1].size() + init_q[2].size() + init_q[3].size() > 0) begin
    for (int p = 0; p < 4; p++)
      next_credit_return(init_q[p], vld[p], pool[p], vc[p], num[p]);   // up to 4 per clock and port
    drive_orig_data_credit_bus(vld, pool, vc, num);
    @(`COMP_DRV_CB);
  end
  vc  = '{default: 2'd0};
  num = '{default: 2'd0};
  drive_orig_data_credit_bus(4'b0000, 4'b0000, vc, num);   // [parity]
  `COMP_DRV_CB.orig_data_credit_init_done <= cfg.port_mask();   // stays high until reset

  if (!cfg.credit_return) return;
  forever begin
    @(`COMP_DRV_CB);
    if (cfg.hold_orig_data_credits) begin   // [credit-stall] nothing is given back now
      vld  = '0;
      pool = '0;
      vc   = '{default: 2'd0};
      num  = '{default: 2'd0};
    end
    else
    for (int p = 0; p < `UPLI_MAX_ORIG_DATA_CREDIT_VLD_WIDTH; p++)
      next_credit_return(orig_data_credit_ret_q[p], vld[p], pool[p], vc[p], num[p]);
    drive_orig_data_credit_bus(vld, pool, vc, num);   // [parity]
    if (vld != 0)
      `uvm_info("UPLI_CREDIT_RET", $sformatf("%s returns OrigData credit(s): vld=%b pool=%b port0 num=%0d",
                driver.get_full_name(), vld, pool, num[0] + 1), UVM_HIGH)
  end
endtask: drive_orig_data_credits

// ==================================================================
task ualink_upli_completer_active_common::interface_connection_handshake();
  // *ClkReq no earlier than one cycle after reset de-assertion (spec 4.1)
  @(`COMP_DRV_CB);
  fork
    begin // Completer -> Originator connection request
      `COMP_DRV_CB.comp_clk_req <= 1'b1;
      wait (`COMP_DRV_CB.orig_clk_ack == 1'b1);
    end
    begin // acknowledge Originator -> Completer connection
      wait (`COMP_DRV_CB.orig_clk_req == 1'b1);
      `COMP_DRV_CB.comp_clk_ack <= 1'b1;
    end
  join
  `uvm_info("UPLI_COMP_HNDSHK", "Completer side connection handshake complete", UVM_MEDIUM)
endtask: interface_connection_handshake

// ==================================================================
// [p2p] collect_requests: one transaction per Request, with all of its
// OrigData beats (beat 0 arrives in the same cycle as ReqVld).
// [ports] The beats of Writes on different ports are mixed, PortID tells them apart. On one
// port the Requests are finished in the order they came.
task ualink_upli_completer_active_common::collect_requests();
  ualink_upli_completer_transaction open_q[4][$];   // received, not finished, per port
  ualink_upli_completer_transaction t;
  upli_parity_vec_t errs;   // [parity]
  bit [1:0] beat, p;
  bit       complete;
  forever begin
    @(`COMP_MON_CB);
    if (rx_drop()) begin   // [parity] Drop Mode: nothing is received, unfinished Writes are discarded
      foreach (open_q[i]) open_q[i].delete();
      continue;
    end
    if (`COMP_MON_CB.req_valid === 1'b1) begin
      t = ualink_upli_completer_transaction::type_id::create("rx_req");
      t.req_vld             = 1;
      t.req_port_id         = `COMP_MON_CB.req_port_id;
      t.req_asi             = `COMP_MON_CB.req_asi;
      t.req_auth_tag        = `COMP_MON_CB.req_auth_tag;
      t.req_src_phys_acc_id = `COMP_MON_CB.req_src_phys_acc_id;
      t.req_dst_phys_acc_id = `COMP_MON_CB.req_dst_phys_acc_id;
      t.req_tag             = `COMP_MON_CB.req_tag;
      t.req_num_beats       = `COMP_MON_CB.req_num_beats;
      t.req_addr            = `COMP_MON_CB.req_addr;
      t.req_cmd             = `COMP_MON_CB.req_cmd;
      t.req_len             = `COMP_MON_CB.req_len;
      t.req_attr            = `COMP_MON_CB.req_attr;
      t.req_meta_data       = `COMP_MON_CB.req_meta_data;
      t.req_vc              = `COMP_MON_CB.req_vc;
      t.req_pool            = `COMP_MON_CB.req_pool;
      open_q[t.req_port_id].push_back(t);
    end
    if (`COMP_MON_CB.orig_data_vld === 1'b1) begin
      p = `COMP_MON_CB.orig_data_port_id;
      t = null;
      foreach (open_q[p][i])
        if (t == null && open_q[p][i].req_cmd[5] && !open_q[p][i].orig_data_last) t = open_q[p][i];
      if (t != null) begin
        t.orig_data_vld     = 1;
        t.orig_data_port_id = p;
        t.orig_data_vc      = `COMP_MON_CB.orig_data_vc;
        t.orig_data_pool    = `COMP_MON_CB.orig_data_pool;
        // [parity] poisoned by the sender, or here because of a parity error (spec 3.1.4.1)
        errs = rx_parity_errs();
        beat = t.orig_data.size();
        if (`COMP_MON_CB.orig_data_error || errs[UPLI_PAR_ORIG_DATA] || errs[UPLI_PAR_ORIG_DATA_BYTE_EN]) begin
          t.orig_data_error = 1;
          t.orig_data_beat_err[beat] = 1'b1;
        end
        t.orig_data.push_back(`COMP_MON_CB.orig_data);
        t.orig_data_byte_en.push_back(`COMP_MON_CB.orig_data_byte_en);
        t.orig_data_last    = `COMP_MON_CB.orig_data_last;
      end
    end
    foreach (open_q[i]) begin
      complete = 1;
      while (open_q[i].size() > 0 && complete) begin
        complete = !open_q[i][0].req_cmd[5] || open_q[i][0].orig_data_last;
        if (complete) finish_request(open_q[i].pop_front());
      end
    end
  end
endtask: collect_requests

// ==================================================================
function void ualink_upli_completer_active_common::finish_request(ualink_upli_completer_transaction t);
  `uvm_info("UPLI_COMP_RX", $sformatf("%s received Req Cmd=0x%0h Tag=0x%0h Addr=0x%0h with %0d OrigData beat(s)",
            driver.get_full_name(), t.req_cmd, t.req_tag, t.req_addr, t.orig_data.size()), UVM_LOW)
  if (!driver.cb_post_receive(t)) return;   // [callback]
  driver.req_out_ap.write(t);
  if (cfg.auto_response) make_response(t);
endfunction: finish_request

// ==================================================================
// [p2p] make_response: Read/AtomicR -> read response, everything else -> write
// response. Status OKAY, tag echoed, source/destination accelerator IDs swapped.
// [spec-fix] One RdRsp beat per 64-byte block a Read touches (rd_rsp_beats()). A
// Write Message is answered on the channel its type asks for and does not touch
// the memory; its RdRsp is one beat of zeros. The response prefers the kind of
// credit (Pool / VC) the Request used, see take_rsp_credits().
// [mem-model] Write/WriteFull data is stored in cfg.mem (per byte enable);
// read data is taken from cfg.mem. Bytes never written return the fill value
// and are noted on the RdRsp entry of the transaction log ("-- MEM:").
function void ualink_upli_completer_active_common::make_response(ualink_upli_completer_transaction t);
  ualink_upli_completer_transaction r;
  int nbeats, nbytes, n_unw, n;
  bit [63:0] first_unw;
  string note;
  if (cfg.mem == null) cfg.mem = ualink_upli_mem_model::type_id::create({cfg.get_name(), "_mem"});
  r = ualink_upli_completer_transaction::type_id::create("auto_rsp");
  if (t.expects_rd_rsp()) begin   // [spec-fix]
    nbytes = (int'(t.req_len) + 1) * 4;
    nbeats = t.rd_rsp_beats();   // [spec-fix]
    r.rd_rsp_vld             = 1;
    r.rd_rsp_port_id         = t.req_port_id;
    r.rd_rsp_tag             = t.req_tag;
    r.rd_rsp_src_phys_acc_id = t.req_dst_phys_acc_id;
    r.rd_rsp_dst_phys_acc_id = t.req_src_phys_acc_id;
    r.rd_rsp_status          = '0;
    r.rd_rsp_vc              = t.req_vc;
    r.rd_rsp_pool            = t.req_pool;   // [spec-fix]
    if (t.is_write_message_cmd()) begin      // [spec-fix] no memory behind a message
      r.rd_rsp_data = new[nbeats];
      if (driver.cb_pre_queue(r)) rd_rsp_q[r.rd_rsp_port_id].push_back(r);   // [callback]
      return;
    end
    n_unw = cfg.mem.read_req(64'(t.req_addr), nbytes, nbeats, r.rd_rsp_data, first_unw);
    `uvm_info("UPLI_MEM", $sformatf("%s read Tag=0x%0h Addr=0x%0h %0d byte(s) in %0d beat(s) from memory",
              driver.get_full_name(), t.req_tag, t.req_addr, nbytes, nbeats), UVM_MEDIUM)
    if (n_unw > 0) begin
      note = $sformatf("MEM: %0d of %0d byte(s) read were never written; returned %s (first at 0x%0h)",
                       n_unw, nbytes, cfg.mem.fill_random ? "random bytes" : $sformatf("fill 0x%02h", cfg.mem.fill_byte),
                       first_unw);
      cfg.mem.put_rd_note(ualink_upli_mem_model::note_key(cfg.station_id, t.req_port_id, t.req_tag), note);
      `uvm_info("UPLI_MEM", $sformatf("%s Tag=0x%0h %s", driver.get_full_name(), t.req_tag, note), UVM_LOW)
    end
    if (driver.cb_pre_queue(r)) rd_rsp_q[r.rd_rsp_port_id].push_back(r);   // [callback]
  end
  else begin
    if (t.req_cmd inside {6'h28, 6'h29}) begin   // Write, WriteFull
      n = cfg.mem.write_req(64'(t.req_addr), t.orig_data, t.orig_data_byte_en);
      `uvm_info("UPLI_MEM", $sformatf("%s wrote Tag=0x%0h Addr=0x%0h %0d byte(s) from %0d beat(s) to memory",
                driver.get_full_name(), t.req_tag, t.req_addr, n, t.orig_data.size()), UVM_MEDIUM)
    end
    r.wr_rsp_vld             = 1;
    r.wr_rsp_port_id         = t.req_port_id;
    r.wr_rsp_tag             = t.req_tag;
    r.wr_rsp_src_phys_acc_id = t.req_dst_phys_acc_id;
    r.wr_rsp_dst_phys_acc_id = t.req_src_phys_acc_id;
    r.wr_rsp_status          = '0;
    r.wr_rsp_vc              = t.req_vc;
    r.wr_rsp_pool            = t.req_pool;   // [spec-fix]
    if (driver.cb_pre_queue(r)) wr_rsp_q[r.wr_rsp_port_id].push_back(r);   // [callback]
  end
endfunction: make_response

// ==================================================================
// [credit-ret] track_consumed_credits: every Request and every OrigData beat
// received used one credit; queue it to be given back on the same port with the
// beat's Pool bit and VC.
task ualink_upli_completer_active_common::track_consumed_credits();
  forever begin
    @(`COMP_MON_CB);
    if (cfg.credit_return && !rx_drop()) begin   // [parity]
      if (`COMP_MON_CB.req_valid === 1'b1)
        req_credit_ret_q[`COMP_MON_CB.req_port_id].push_back(
          credit_ret_entry(`COMP_MON_CB.req_pool, `COMP_MON_CB.req_vc));   // [credit-init]
      if (`COMP_MON_CB.orig_data_vld === 1'b1)
        orig_data_credit_ret_q[`COMP_MON_CB.orig_data_port_id].push_back(
          credit_ret_entry(`COMP_MON_CB.orig_data_pool, `COMP_MON_CB.orig_data_vc));   // [credit-init]
    end
  end
endtask: track_consumed_credits

// ==================================================================
// [parity] One cycle of the req credit bus, all four ports, with its parity.
task ualink_upli_completer_active_common::drive_req_credit_bus(bit [3:0] vld, bit [3:0] pool, bit [1:0] vc[4], bit [1:0] num[4]);
  if (vld != 0) cb_credit(UPLI_CREDIT_REQ, vld, pool, vc, num);   // [callback]
  `COMP_DRV_CB.req_credit_vld        <= vld;
  `COMP_DRV_CB.req_credit_pool       <= pool;
  `COMP_DRV_CB.req_credit_port0_vc   <= vc[0];
  `COMP_DRV_CB.req_credit_port1_vc   <= vc[1];
  `COMP_DRV_CB.req_credit_port2_vc   <= vc[2];
  `COMP_DRV_CB.req_credit_port3_vc   <= vc[3];
  `COMP_DRV_CB.req_credit_port0_num  <= num[0];
  `COMP_DRV_CB.req_credit_port1_num  <= num[1];
  `COMP_DRV_CB.req_credit_port2_num  <= num[2];
  `COMP_DRV_CB.req_credit_port3_num  <= num[3];
  `COMP_DRV_CB.req_credit_vld_parity <= (^vld) ^ parity_inj(UPLI_PAR_REQ_CREDIT_VLD, vld != 0);
  `COMP_DRV_CB.req_credit_parity     <= (^{pool, vc[0], vc[1], vc[2], vc[3], num[0], num[1], num[2], num[3]})
                                          ^ parity_inj(UPLI_PAR_REQ_CREDIT, vld != 0);
endtask: drive_req_credit_bus

// ==================================================================
// [parity] One cycle of the orig_data credit bus, all four ports, with its parity.
task ualink_upli_completer_active_common::drive_orig_data_credit_bus(bit [3:0] vld, bit [3:0] pool, bit [1:0] vc[4], bit [1:0] num[4]);
  if (vld != 0) cb_credit(UPLI_CREDIT_ORIG_DATA, vld, pool, vc, num);   // [callback]
  `COMP_DRV_CB.orig_data_credit_vld        <= vld;
  `COMP_DRV_CB.orig_data_credit_pool       <= pool;
  `COMP_DRV_CB.orig_data_credit_port0_vc   <= vc[0];
  `COMP_DRV_CB.orig_data_credit_port1_vc   <= vc[1];
  `COMP_DRV_CB.orig_data_credit_port2_vc   <= vc[2];
  `COMP_DRV_CB.orig_data_credit_port3_vc   <= vc[3];
  `COMP_DRV_CB.orig_data_credit_port0_num  <= num[0];
  `COMP_DRV_CB.orig_data_credit_port1_num  <= num[1];
  `COMP_DRV_CB.orig_data_credit_port2_num  <= num[2];
  `COMP_DRV_CB.orig_data_credit_port3_num  <= num[3];
  `COMP_DRV_CB.orig_data_credit_vld_parity <= (^vld) ^ parity_inj(UPLI_PAR_ORIG_DATA_CREDIT_VLD, vld != 0);
  `COMP_DRV_CB.orig_data_credit_parity     <= (^{pool, vc[0], vc[1], vc[2], vc[3], num[0], num[1], num[2], num[3]})
                                          ^ parity_inj(UPLI_PAR_ORIG_DATA_CREDIT, vld != 0);
endtask: drive_orig_data_credit_bus

`endif // UALINK_UPLI_COMPLETER_ACTIVE_COMMON_SV
