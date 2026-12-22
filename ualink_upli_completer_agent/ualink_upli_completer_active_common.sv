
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

  // [p2p] responses waiting to be driven
  ualink_upli_completer_transaction wr_rsp_q[$];
  ualink_upli_completer_transaction rd_rsp_q[$];

  // [credit-ret] one entry per Request / OrigData beat received, per port:
  //              its Pool bit and VC (credit_ret_entry). Given back by drive_*_credits().
  int req_credit_ret_q[`UPLI_MAX_REQ_CREDIT_VLD_WIDTH][$];
  int orig_data_credit_ret_q[`UPLI_MAX_ORIG_DATA_CREDIT_VLD_WIDTH][$];
  extern virtual task track_consumed_credits();
  // [p2p] collects each Request + its OrigData beats; builds auto responses
  extern virtual task collect_requests();
  extern virtual function void make_response(ualink_upli_completer_transaction t);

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

endclass: ualink_upli_completer_active_common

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
  wr_rsp_q.delete();
  rd_rsp_q.delete();
  foreach (req_credit_ret_q[i])       req_credit_ret_q[i].delete();
  foreach (orig_data_credit_ret_q[i]) orig_data_credit_ret_q[i].delete();
endtask: update_on_reset

// ==================================================================
function ualink_upli_completer_active_common::drive_xact(ualink_upli_transaction xact);
  // [p2p] responses handed in by a sequence (e.g. a TL forwarding its peer's response)
  ualink_upli_completer_transaction t;
  if (!$cast(t, xact)) return 0;
  if (t.wr_rsp_vld) wr_rsp_q.push_back(t);
  if (t.rd_rsp_vld) rd_rsp_q.push_back(t);
  return 1;
endfunction: drive_xact


// ==================================================================
task ualink_upli_completer_active_common::drive_wr_rsp_channel();
  // [p2p] drive queued Write Responses, one WrRsp credit each
  ualink_upli_completer_transaction r;
  wait (is_orig_if_handshake_done && is_comp_if_handshake_done);
  forever begin
    if (drop_mode) wr_rsp_q.delete();   // [parity] Drop Mode: nothing more is sent
    if (wr_rsp_q.size() > 0 &&
        credit_init_ok(upli_wr_rsp_channel_credit_init_complete, wr_rsp_q[0].wr_rsp_port_id) &&   // [credit-init]
        upli_wr_rsp_channel_credit_pool[wr_rsp_q[0].wr_rsp_port_id] > 0) begin
      r = wr_rsp_q.pop_front();
      upli_wr_rsp_channel_credit_pool[r.wr_rsp_port_id]--;
      `COMP_DRV_CB.wr_rsp_port_id         <= r.wr_rsp_port_id;
      `COMP_DRV_CB.wr_rsp_auth_tag        <= r.wr_rsp_auth_tag;
      `COMP_DRV_CB.wr_rsp_src_phys_acc_id <= r.wr_rsp_src_phys_acc_id;
      `COMP_DRV_CB.wr_rsp_dst_phys_acc_id <= r.wr_rsp_dst_phys_acc_id;
      `COMP_DRV_CB.wr_rsp_tag             <= r.wr_rsp_tag;
      `COMP_DRV_CB.wr_rsp_status          <= r.wr_rsp_status;
      `COMP_DRV_CB.wr_rsp_vc              <= r.wr_rsp_vc;
      `COMP_DRV_CB.wr_rsp_pool            <= r.wr_rsp_pool;
      `COMP_DRV_CB.wr_rsp_vld             <= 1'b1;
      `COMP_DRV_CB.wr_rsp_vld_parity      <= 1'b1 ^ parity_inj(UPLI_PAR_WR_RSP_VLD);   // [parity]
      `COMP_DRV_CB.wr_rsp_parity          <= (^{r.wr_rsp_tag, r.wr_rsp_status, r.wr_rsp_src_phys_acc_id,
                                                r.wr_rsp_dst_phys_acc_id, r.wr_rsp_port_id, r.wr_rsp_vc})
                                             ^ parity_inj(UPLI_PAR_WR_RSP);
      @(`COMP_DRV_CB);
      `COMP_DRV_CB.wr_rsp_vld             <= 1'b0;
      `COMP_DRV_CB.wr_rsp_vld_parity      <= 1'b0;   // [parity]
      `uvm_info("UPLI_COMP_TX", $sformatf("%s drove WrRsp Tag=0x%0h Status=%0d",
                driver.get_full_name(), r.wr_rsp_tag, r.wr_rsp_status), UVM_LOW)
    end
    else
      @(`COMP_DRV_CB);
  end
endtask: drive_wr_rsp_channel


// ==================================================================
task ualink_upli_completer_active_common::drive_rd_rsp_channel();
  // [p2p] drive queued Read Responses: all beats back to back, one RdRsp credit per beat
  ualink_upli_completer_transaction r;
  int nb;
  bit [`UPLI_MAX_RD_RSP_DATA_WIDTH-1:0]        data;       // [parity]
  bit [`UPLI_MAX_RD_RSP_DATA_PARITY_WIDTH-1:0] data_par;
  bit [`UPLI_MAX_RD_RSP_NUM_BEATS_WIDTH-1:0]   num_beats;
  bit [`UPLI_MAX_RD_RSP_OFFSET_WIDTH-1:0]      offset;
  bit last, err;
  wait (is_orig_if_handshake_done && is_comp_if_handshake_done);
  forever begin
    if (drop_mode) rd_rsp_q.delete();   // [parity] Drop Mode: nothing more is sent
    if (rd_rsp_q.size() > 0 && rd_rsp_q[0].rd_rsp_data.size() == 0)
      rd_rsp_q[0].rd_rsp_data = new[1];
    if (rd_rsp_q.size() > 0 &&
        credit_init_ok(upli_rd_rsp_channel_credit_init_complete, rd_rsp_q[0].rd_rsp_port_id) &&   // [credit-init]
        upli_rd_rsp_channel_credit_pool[rd_rsp_q[0].rd_rsp_port_id] >= rd_rsp_q[0].rd_rsp_data.size()) begin
      r  = rd_rsp_q.pop_front();
      nb = r.rd_rsp_data.size();
      upli_rd_rsp_channel_credit_pool[r.rd_rsp_port_id] -= nb;
      for (int b = 0; b < nb; b++) begin
        data      = r.rd_rsp_data[b];
        num_beats = nb - 1;
        offset    = b;
        last      = (b == nb-1);
        err       = (r.rd_rsp_data_beat_err != 0) ? r.rd_rsp_data_beat_err[offset] : r.rd_rsp_data_error;   // [parity]
        `COMP_DRV_CB.rd_rsp_port_id         <= r.rd_rsp_port_id;
        `COMP_DRV_CB.rd_rsp_auth_tag        <= r.rd_rsp_auth_tag;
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
        `COMP_DRV_CB.rd_rsp_pool            <= r.rd_rsp_pool;
        `COMP_DRV_CB.rd_rsp_vld             <= 1'b1;
        // [parity] good parity on all 64 bytes, also on poisoned or unread ones
        for (int i = 0; i < `UPLI_MAX_RD_RSP_DATA_PARITY_WIDTH; i++) data_par[i] = ^data[64*i +: 64];
        if (parity_inj(UPLI_PAR_RD_RSP_DATA)) data_par ^= 1 << $urandom_range(`UPLI_MAX_RD_RSP_DATA_PARITY_WIDTH-1);
        `COMP_DRV_CB.rd_rsp_vld_parity      <= 1'b1 ^ parity_inj(UPLI_PAR_RD_RSP_VLD);
        `COMP_DRV_CB.rd_rsp_data_parity     <= data_par;
        `COMP_DRV_CB.rd_rsp_parity          <= (^{r.rd_rsp_tag, r.rd_rsp_status, offset, last, num_beats,
                                                  r.rd_rsp_vc, r.rd_rsp_src_phys_acc_id, r.rd_rsp_dst_phys_acc_id,
                                                  r.rd_rsp_port_id, err}) ^ parity_inj(UPLI_PAR_RD_RSP);
        @(`COMP_DRV_CB);
      end
      `COMP_DRV_CB.rd_rsp_vld  <= 1'b0;
      `COMP_DRV_CB.rd_rsp_vld_parity <= 1'b0;   // [parity]
      `COMP_DRV_CB.rd_rsp_last <= 1'b0;
      `uvm_info("UPLI_COMP_TX", $sformatf("%s drove RdRsp Tag=0x%0h with %0d data beat(s)",
                driver.get_full_name(), r.rd_rsp_tag, nb), UVM_LOW)
    end
    else
      @(`COMP_DRV_CB);
  end
endtask: drive_rd_rsp_channel


// ==================================================================
task ualink_upli_completer_active_common::drive_req_credits();
  // [hndshk] Releases cfg.max_number_of_pool_request_cmd_credit[0] Pool credits on
  // port 0, then asserts ReqCreditInitDone[0] (spec 2.6).
  // [credit-ret] Then gives back one Request credit per Request received, on the
  // same port and as the same Pool/VC credit, up to 4 per port per cycle.
  int remaining;
  int n;
  bit [`UPLI_MAX_REQ_CREDIT_VLD_WIDTH-1:0]       vld;
  bit [`UPLI_MAX_REQ_CREDIT_VLD_WIDTH-1:0]       pool;
  bit [`UPLI_MAX_REQ_CREDIT_PORT0_VC_WIDTH-1:0]  vc[`UPLI_MAX_REQ_CREDIT_VLD_WIDTH];
  bit [`UPLI_MAX_REQ_CREDIT_PORT0_NUM_WIDTH-1:0] num[`UPLI_MAX_REQ_CREDIT_VLD_WIDTH];

  // Credits only after the Completer->Originator connection (spec 4.3)
  wait (is_comp_if_handshake_done == 1);
  @(`COMP_DRV_CB);

  remaining = cfg.max_number_of_pool_request_cmd_credit[0];
  while (remaining > 0) begin
    n = (remaining > 4) ? 4 : remaining;      // *Num is 2 bits = value+1
    vc     = '{default: 2'd0};   // [parity] all ports are driven, never X
    num    = '{default: 2'd0};
    num[0] = n - 1;
    drive_req_credit_bus(4'b0001, 4'b0001, vc, num);
    @(`COMP_DRV_CB);
    remaining -= n;
  end
  vc  = '{default: 2'd0};
  num = '{default: 2'd0};
  drive_req_credit_bus(4'b0000, 4'b0000, vc, num);   // [parity]
  `COMP_DRV_CB.req_credit_init_done <= 4'b0001;   // stays high until reset

  if (!cfg.credit_return) return;
  forever begin
    @(`COMP_DRV_CB);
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
  // [orig-data] Releases cfg.max_number_of_pool_orig_data_credit[0] Pool credits on
  // port 0, then asserts OrigDataCreditInitDone[0].
  // [credit-ret] Then gives back one OrigData credit per OrigData beat received,
  // on the same port and as the same Pool/VC credit, up to 4 per port per cycle.
  int remaining;
  int n;
  bit [`UPLI_MAX_ORIG_DATA_CREDIT_VLD_WIDTH-1:0]       vld;
  bit [`UPLI_MAX_ORIG_DATA_CREDIT_VLD_WIDTH-1:0]       pool;
  bit [`UPLI_MAX_ORIG_DATA_CREDIT_PORT0_VC_WIDTH-1:0]  vc[`UPLI_MAX_ORIG_DATA_CREDIT_VLD_WIDTH];
  bit [`UPLI_MAX_ORIG_DATA_CREDIT_PORT0_NUM_WIDTH-1:0] num[`UPLI_MAX_ORIG_DATA_CREDIT_VLD_WIDTH];

  wait (is_comp_if_handshake_done == 1);
  @(`COMP_DRV_CB);

  remaining = cfg.max_number_of_pool_orig_data_credit[0];
  while (remaining > 0) begin
    n = (remaining > 4) ? 4 : remaining;      // *Num is 2 bits = value+1
    vc     = '{default: 2'd0};   // [parity] all ports are driven, never X
    num    = '{default: 2'd0};
    num[0] = n - 1;
    drive_orig_data_credit_bus(4'b0001, 4'b0001, vc, num);
    @(`COMP_DRV_CB);
    remaining -= n;
  end
  vc  = '{default: 2'd0};
  num = '{default: 2'd0};
  drive_orig_data_credit_bus(4'b0000, 4'b0000, vc, num);   // [parity]
  `COMP_DRV_CB.orig_data_credit_init_done <= 4'b0001;   // stays high until reset

  if (!cfg.credit_return) return;
  forever begin
    @(`COMP_DRV_CB);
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
task ualink_upli_completer_active_common::collect_requests();
  ualink_upli_completer_transaction t;
  upli_parity_vec_t errs;   // [parity]
  bit [1:0] beat;
  forever begin
    @(`COMP_MON_CB);
    if (`COMP_MON_CB.req_valid === 1'b1 && !rx_drop()) begin   // [parity]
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
      if (t.req_cmd[5]) begin   // Write/Atomic class: OrigData beats follow
        forever begin
          if (rx_drop()) break;   // [parity] Drop Mode in the middle of a Write
          if (`COMP_MON_CB.orig_data_vld === 1'b1) begin
            t.orig_data_vld     = 1;
            t.orig_data_port_id = `COMP_MON_CB.orig_data_port_id;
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
            if (`COMP_MON_CB.orig_data_last === 1'b1) break;
          end
          @(`COMP_MON_CB);
        end
      end
      if (rx_drop()) continue;   // [parity] the unfinished Write is discarded
      `uvm_info("UPLI_COMP_RX", $sformatf("%s received Req Cmd=0x%0h Tag=0x%0h Addr=0x%0h with %0d OrigData beat(s)",
                driver.get_full_name(), t.req_cmd, t.req_tag, t.req_addr, t.orig_data.size()), UVM_LOW)
      driver.req_out_ap.write(t);
      if (cfg.auto_response) make_response(t);
    end
  end
endtask: collect_requests

// ==================================================================
// [p2p] make_response: Read/AtomicR -> read response (data beats = bytes/64,
// 1..4), everything else -> write response. Status OKAY, tag echoed,
// source/destination accelerator IDs swapped, Pool credit.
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
  if (t.req_cmd inside {6'h03, 6'h30}) begin
    nbytes = (int'(t.req_len) + 1) * 4;
    nbeats = (nbytes + 63) / 64;
    if (nbeats < 1) nbeats = 1;
    if (nbeats > 4) nbeats = 4;
    r.rd_rsp_vld             = 1;
    r.rd_rsp_port_id         = t.req_port_id;
    r.rd_rsp_tag             = t.req_tag;
    r.rd_rsp_src_phys_acc_id = t.req_dst_phys_acc_id;
    r.rd_rsp_dst_phys_acc_id = t.req_src_phys_acc_id;
    r.rd_rsp_status          = '0;
    r.rd_rsp_vc              = t.req_vc;
    r.rd_rsp_pool            = 1'b1;
    n_unw = cfg.mem.read_req(64'(t.req_addr), nbytes, nbeats, r.rd_rsp_data, first_unw);
    `uvm_info("UPLI_MEM", $sformatf("%s read Tag=0x%0h Addr=0x%0h %0d byte(s) in %0d beat(s) from memory",
              driver.get_full_name(), t.req_tag, t.req_addr, nbytes, nbeats), UVM_MEDIUM)
    if (n_unw > 0) begin
      note = $sformatf("MEM: %0d of %0d byte(s) read were never written; returned %s (first at 0x%0h)",
                       n_unw, nbytes, cfg.mem.fill_random ? "random bytes" : $sformatf("fill 0x%02h", cfg.mem.fill_byte),
                       first_unw);
      cfg.mem.put_rd_note(int'(t.req_tag), note);
      `uvm_info("UPLI_MEM", $sformatf("%s Tag=0x%0h %s", driver.get_full_name(), t.req_tag, note), UVM_LOW)
    end
    rd_rsp_q.push_back(r);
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
    r.wr_rsp_pool            = 1'b1;
    wr_rsp_q.push_back(r);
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
