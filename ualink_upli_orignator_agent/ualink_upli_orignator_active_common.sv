
`ifndef UALINK_UPLI_ORIGNATOR_ACTIVE_COMMON_SV
`define UALINK_UPLI_ORIGNATOR_ACTIVE_COMMON_SV

typedef class ualink_upli_originator_driver;
`define ORIG_DRV_CB driver_mp.upli_orignator_drv_cb

class ualink_upli_orignator_active_common #(
    type DRIVER_MP = virtual ualink_upli_orignator_interface.upli_orig_drv_mp,
    type MONITOR_MP = virtual ualink_upli_orignator_interface.upli_orig_mon_mp)
    extends ualink_upli_orignator_common #(MONITOR_MP);

  // Driver modport for Orignator.
  protected DRIVER_MP driver_mp;

  // ualink_upli_originator_driver driver handle.
  ualink_upli_originator_driver driver;

  // [p2p] collect WrRsp beats and complete RdRsp bursts -> driver.rsp_out_ap
  extern virtual task collect_wr_responses();
  extern virtual task collect_rd_responses();

  //Queue to store UPLI Request, per port
  ualink_upli_orignator_transaction upli_req_q[2**`UPLI_MAX_REQ_PORT_ID_WIDTH][$];

  // [ports] Write whose OrigData beats are being sent, per port, null = none
  ualink_upli_orignator_transaction upli_req_data_q[2**`UPLI_MAX_REQ_PORT_ID_WIDTH];
  protected int unsigned            m_next_beat[2**`UPLI_MAX_REQ_PORT_ID_WIDTH];
  protected int unsigned            m_num_beats[2**`UPLI_MAX_REQ_PORT_ID_WIDTH];

  //Queue to store UPLI Write response credit update packet
  ualink_upli_orignator_transaction upli_wr_rsp_credit_q[$];

  //Queue to store UPLI Read response credit update packet
  ualink_upli_orignator_transaction upli_rd_rsp_credit_q[$];

  // [credit-ret] one entry per WrRsp / RdRsp beat received, per port:
  //              its Pool bit and VC (credit_ret_entry). Given back by drive_*_rsp_credits().
  int wr_rsp_credit_ret_q[`UPLI_MAX_WR_RSP_CREDIT_VLD_WIDTH][$];
  int rd_rsp_credit_ret_q[`UPLI_MAX_RD_RSP_CREDIT_VLD_WIDTH][$];
  extern virtual task track_consumed_credits();

  // Current TDM port value.
  bit [`UPLI_MAX_REQ_PORT_ID_WIDTH-1:0] current_tdm_val;

  // TO check TDM set as per first request port_id or not.
  bit tdm_set_to_port_id_after_reset = 0;

  /**
   * CONSTRCTUR: Create a new ualink_upli_orignator_active_common class instance.
   *
   * @param cfg ualink_upli_config config class handle
   * @param reporter uvm_report_object class handle
   */
  extern function new (ualink_upli_config cfg, uvm_report_object reporter);

  /**
   * start to start all the process
   */
  extern virtual task start();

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
   * drive_req_channel to drive request channel signals
   */
  extern virtual task drive_req_channel();

  /**
   * drive_orig_data_channel to drive origantor data channel signals
   */
  extern virtual task drive_orig_data_channel();

  // [ports] all signals of the Request channel, for one cycle
  extern virtual task drive_request(ualink_upli_orignator_transaction xact);

  // [orig-data] number of OrigData beats to drive for a Write/Atomic
  extern virtual function int unsigned num_orig_data_beats(ualink_upli_orignator_transaction xact);

  // [orig-data] all signals of the OrigData channel, for one cycle: beat b of nbeats
  extern virtual task drive_orig_data_beat(ualink_upli_orignator_transaction xact, int unsigned b, int unsigned nbeats);

  /**
   * drive_wr_rsp_credits to drive write response channel credit signals
   */
  extern virtual task drive_wr_rsp_credits();

  /**
   * drive_rd_rsp_credits to drive read response and data channel credit signals
   */
  extern virtual task drive_rd_rsp_credits();

  /**
   * interface_connection_handshake to do UPLI interface connection handshake.
   */
  extern virtual task interface_connection_handshake();

  /**
   * set_interface to set all the virtual interfaces.
   */
  extern virtual function set_interface(virtual ualink_upli_orignator_interface orig_vif);

  /**
   * check_credit_to_send_req to check credit of request and orignator data based on request type before driving request to interface.
   */
  extern virtual function bit check_credit_to_send_req(ualink_upli_orignator_transaction xact);

  // [parity] drive one cycle of a credit bus together with its two parity signals
  extern virtual task drive_wr_rsp_credit_bus(bit [3:0] vld, bit [3:0] pool, bit [1:0] vc[4], bit [1:0] num[4]);
  extern virtual task drive_rd_rsp_credit_bus(bit [3:0] vld, bit [3:0] pool, bit [1:0] vc[4], bit [1:0] num[4]);

  // [parity] ReqParity and ReqAddrParity over the fields as they are driven (masked)
  extern virtual function bit req_ctrl_parity(ualink_upli_orignator_transaction xact);
  extern virtual function bit req_addr_parity(ualink_upli_orignator_transaction xact);

  // [callback]
  extern virtual function void cb_parity(upli_parity_e sig, ref bit invert);
  extern virtual function void cb_credit(upli_credit_ch_e ch, ref bit [3:0] vld, ref bit [3:0] pool,
                                         ref bit [1:0] vc[4], ref bit [1:0] num[4]);

endclass: ualink_upli_orignator_active_common

// ==================================================================
function void ualink_upli_orignator_active_common::cb_parity(upli_parity_e sig, ref bit invert);
  driver.cb_pre_parity(sig, invert);
endfunction: cb_parity

// ==================================================================
function void ualink_upli_orignator_active_common::cb_credit(upli_credit_ch_e ch, ref bit [3:0] vld, ref bit [3:0] pool,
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
function ualink_upli_orignator_active_common::new (ualink_upli_config cfg, uvm_report_object reporter);
  super.new(cfg, reporter);
endfunction : new

// ==================================================================
function ualink_upli_orignator_active_common::set_interface(virtual ualink_upli_orignator_interface orig_vif);
  super.set_interface(orig_vif);
  driver_mp = orig_vif.upli_orig_drv_mp;
endfunction: set_interface

// ==================================================================
task ualink_upli_orignator_active_common::start();

  super.start();

  fork
    interface_connection_handshake();
    drive_req_channel();
    drive_orig_data_channel();
    drive_wr_rsp_credits();
    drive_rd_rsp_credits();
    collect_wr_responses();   // [p2p]
    collect_rd_responses();   // [p2p]
    track_consumed_credits();   // [credit-ret]
  join_none

  wait fork;
endtask: start

// ==================================================================
task ualink_upli_orignator_active_common::async_init_signals();
  // [hndshk] async_init: inactive values while reset is asserted (spec 4.1)
  `ORIG_DRV_CB.orig_clk_req          <= 1'b0;
  `ORIG_DRV_CB.orig_clk_ack          <= 1'b0;
  `ORIG_DRV_CB.req_valid             <= 1'b0;
  `ORIG_DRV_CB.req_auth_tag          <= '0;   // [spec-fix] 0 whenever ReqVld is 0
  `ORIG_DRV_CB.orig_data_vld         <= 1'b0;
  `ORIG_DRV_CB.wr_rsp_credit_vld     <= '0;
  `ORIG_DRV_CB.rd_rsp_credit_vld     <= '0;
  // [parity] even parity of the inactive *Vld / *CreditVld, checked every cycle
  `ORIG_DRV_CB.req_vld_parity           <= 1'b0;
  `ORIG_DRV_CB.orig_data_vld_parity     <= 1'b0;
  `ORIG_DRV_CB.wr_rsp_credit_vld_parity <= 1'b0;
  `ORIG_DRV_CB.rd_rsp_credit_vld_parity <= 1'b0;
  // [credit-init] low until the initial credits are out, also after a second reset
  `ORIG_DRV_CB.wr_rsp_credit_init_done <= '0;
  `ORIG_DRV_CB.rd_rsp_credit_init_done <= '0;
endtask: async_init_signals

// ==================================================================
task ualink_upli_orignator_active_common::initialize_signals();

endtask: initialize_signals

// ==================================================================
task ualink_upli_orignator_active_common::update_on_reset();

  super.update_on_reset();

  foreach (upli_req_q[i]) upli_req_q[i].delete();
  foreach (upli_req_data_q[i]) upli_req_data_q[i] = null;

  upli_wr_rsp_credit_q.delete();
  upli_rd_rsp_credit_q.delete();
  foreach (wr_rsp_credit_ret_q[i]) wr_rsp_credit_ret_q[i].delete();   // [credit-ret]
  foreach (rd_rsp_credit_ret_q[i]) rd_rsp_credit_ret_q[i].delete();

  current_tdm_val = 0;
  tdm_set_to_port_id_after_reset = 0;

endtask: update_on_reset

// ==================================================================
function ualink_upli_orignator_active_common::drive_xact(ualink_upli_transaction xact);

  ualink_upli_orignator_transaction req;

  // [acc-id] in the item of the sequence, so that the sequence sees the IDs too
  if (xact.req_vld) begin
    if (cfg.req_src_acc_id >= 0) xact.req_src_phys_acc_id = cfg.req_src_acc_id;
    if (cfg.req_dst_acc_id >= 0) xact.req_dst_phys_acc_id = cfg.req_dst_acc_id;
  end

  $cast(req, xact.clone());
  req.set_id_info(xact);

  if (req.is_credit_update_pkt() && (cfg.send_credit_auto == 0)) begin
    if (req.is_wr_rsp_credit_update_pkt) upli_wr_rsp_credit_q.push_back(req);
    if (req.is_rd_rsp_credit_update_pkt) upli_rd_rsp_credit_q.push_back(req);
  end

  if (req.is_request_pkt() && driver.cb_pre_queue(req)) begin   // [callback]
    if (req.req_port_id >= cfg.num_ports()) begin   // [ports] it would never get a turn
      `uvm_error("UPLI_PORT", $sformatf("%s: Request Tag=0x%0h for port %0d dropped, this station has %0d port(s)",
                                        driver.get_full_name(), req.req_tag, req.req_port_id, cfg.num_ports()))
      return 0;
    end
    // If it's first request after reset, set the current TDM value.
    if (tdm_set_to_port_id_after_reset == 0) begin 
      current_tdm_val = req.req_port_id;
      tdm_set_to_port_id_after_reset = 1;
    end
    upli_req_q[req.req_port_id].push_back(req);
  end

endfunction: drive_xact

// ==================================================================
task ualink_upli_orignator_active_common::interface_connection_handshake();
  // [hndshk] orig handshake: *ClkReq no earlier than one cycle after reset
  // de-assertion (spec 4.1). Originator must not wait for the Completer (4.3).
  @(`ORIG_DRV_CB);
  fork
    begin // Originator -> Completer connection request
      `ORIG_DRV_CB.orig_clk_req <= 1'b1;
      wait (`ORIG_DRV_CB.comp_clk_ack == 1'b1);
    end
    begin // acknowledge Completer -> Originator connection
      wait (`ORIG_DRV_CB.comp_clk_req == 1'b1);
      `ORIG_DRV_CB.orig_clk_ack <= 1'b1;
    end
  join
  `uvm_info("UPLI_ORIG_HNDSHK", "Originator side connection handshake complete", UVM_MEDIUM)
endtask: interface_connection_handshake

// ==================================================================
// [ports] The Request and the OrigData channel, one cycle per pass. The ports take turns,
// 0, 1, 2, 3, 0, .. (spec 2.5): in its turn a port sends the next OrigData beat of its
// Write, else its next Request. So the Writes of different ports overlap, and the beats of
// one Write are num_ports() clocks apart. With one port they are back to back.
task ualink_upli_orignator_active_common::drive_req_channel();

  ualink_upli_orignator_transaction xact, done;
  int unsigned p;
  bit          req_driven, data_driven;

  forever begin

    // Wait for initail request after reset to set TDM port value and
    // Interface handshake to complete before initiating any request.
    if (!(tdm_set_to_port_id_after_reset && is_orig_if_handshake_done && is_comp_if_handshake_done)) begin
      wait (tdm_set_to_port_id_after_reset && is_orig_if_handshake_done && is_comp_if_handshake_done);
      @(`ORIG_DRV_CB);   // [ports] the first turn starts at a clock edge, whenever the Request came
    end

    // [parity] Drop Mode: queued requests are discarded, nothing more is sent
    if (drop_mode) foreach (upli_req_q[i]) upli_req_q[i].delete();

    p           = current_tdm_val;
    done        = null;
    req_driven  = 0;
    data_driven = 0;

    if (upli_req_data_q[p] == null && upli_req_q[p].size() > 0 && check_credit_to_send_req(upli_req_q[p][0])) begin
      xact = upli_req_q[p].pop_front();
      driver.cb_pre_drive(xact);   // [callback]
      drive_request(xact);
      req_driven = 1;
      done       = xact;
      if (xact.has_orig_data()) begin   // [spec-fix] also Write Message
        m_next_beat[p] = 0;
        m_num_beats[p] = num_orig_data_beats(xact);
        if (m_num_beats[p] > 0) begin
          upli_req_data_q[p] = xact;
          done               = null;
        end
      end
    end

    // [orig-data] beat 0 in the same cycle as ReqVld
    if (upli_req_data_q[p] != null) begin
      drive_orig_data_beat(upli_req_data_q[p], m_next_beat[p], m_num_beats[p]);
      data_driven = 1;
      m_next_beat[p]++;
      if (m_next_beat[p] == m_num_beats[p]) begin
        done               = upli_req_data_q[p];
        upli_req_data_q[p] = null;
      end
    end

    if (!req_driven) begin
      `ORIG_DRV_CB.req_valid            <= 1'b0;
      `ORIG_DRV_CB.req_auth_tag         <= '0;     // [spec-fix]
      `ORIG_DRV_CB.req_vld_parity       <= 1'b0;   // [parity]
    end
    if (!data_driven) begin
      `ORIG_DRV_CB.orig_data_vld        <= 1'b0;
      `ORIG_DRV_CB.orig_data_vld_parity <= 1'b0;   // [parity]
      `ORIG_DRV_CB.orig_data_last       <= 1'b0;
    end

    @(`ORIG_DRV_CB);

    if (done != null) begin
      if (data_driven)
        `uvm_info("UPLI_ORIG_DATA", $sformatf("Drove Write ReqTag=0x%0h with %0d OrigData beat(s)", done.req_tag, m_num_beats[p]), UVM_MEDIUM)
      driver.cb_post_drive(done);   // [callback]
    end

    // Next TDM port value
    current_tdm_val = (p + 1) % cfg.num_ports();

  end

endtask: drive_req_channel

// ==================================================================
task ualink_upli_orignator_active_common::drive_request(ualink_upli_orignator_transaction xact);
  `ORIG_DRV_CB.req_port_id         <= xact.req_port_id &
                                      ( {`UPLI_MAX_REQ_PORT_ID_WIDTH{1'b1}} >>
                                        (`UPLI_MAX_REQ_PORT_ID_WIDTH - cfg.req_port_id_width) );
  `ORIG_DRV_CB.req_asi             <= xact.req_asi &
                                      ( {`UPLI_MAX_REQ_ASI_WIDTH{1'b1}} >>
                                       (`UPLI_MAX_REQ_ASI_WIDTH - cfg.req_asi_width ));
  // [spec-fix] 0 unless Authorization is active
  `ORIG_DRV_CB.req_auth_tag        <= !cfg.auth_active ? '0 : xact.req_auth_tag &
                                      ( {`UPLI_MAX_REQ_AUTH_TAG_WIDTH{1'b1}} >>
                                       (`UPLI_MAX_REQ_AUTH_TAG_WIDTH - cfg.req_auth_tag_width) );
  `ORIG_DRV_CB.req_src_phys_acc_id <= xact.req_src_phys_acc_id &
                                      ( {`UPLI_MAX_REQ_SRC_PHYS_ACC_ID_WIDTH{1'b1}} >>
                                       (`UPLI_MAX_REQ_SRC_PHYS_ACC_ID_WIDTH -
                                        cfg.req_src_phys_acc_id_width) );
  `ORIG_DRV_CB.req_dst_phys_acc_id <= xact.req_dst_phys_acc_id &
                                      ( {`UPLI_MAX_REQ_DST_PHYS_ACC_ID_WIDTH{1'b1}} >>
                                       (`UPLI_MAX_REQ_DST_PHYS_ACC_ID_WIDTH -
                                        cfg.req_dst_phys_acc_id_width ));
  `ORIG_DRV_CB.req_tag             <= xact.req_tag &
                                      ( {`UPLI_MAX_REQ_TAG_WIDTH{1'b1}} >>
                                       (`UPLI_MAX_REQ_TAG_WIDTH - cfg.req_tag_width));
  `ORIG_DRV_CB.req_num_beats       <= xact.req_num_beats &
                                      ({`UPLI_MAX_REQ_NUM_BEATS_WIDTH{1'b1}} >>
                                       (`UPLI_MAX_REQ_NUM_BEATS_WIDTH - cfg.req_num_beats_width));
  `ORIG_DRV_CB.req_addr            <= xact.req_addr &
                                      ( {`UPLI_MAX_REQ_ADDR_WIDTH{1'b1}} >>
                                       (`UPLI_MAX_REQ_ADDR_WIDTH - cfg.req_addr_width));
  `ORIG_DRV_CB.req_cmd             <= xact.req_cmd &
                                      ( {`UPLI_MAX_REQ_CMD_WIDTH{1'b1}} >>
                                       (`UPLI_MAX_REQ_CMD_WIDTH - cfg.req_cmd_width));
  `ORIG_DRV_CB.req_len             <= xact.req_len &
                                      ( {`UPLI_MAX_REQ_LEN_WIDTH{1'b1}} >>
                                       (`UPLI_MAX_REQ_LEN_WIDTH - cfg.req_len_width));
  `ORIG_DRV_CB.req_attr            <= xact.req_attr &
                                      ( {`UPLI_MAX_REQ_ATTR_WIDTH{1'b1}} >>
                                       (`UPLI_MAX_REQ_ATTR_WIDTH - cfg.req_attr_width));
  `ORIG_DRV_CB.req_meta_data       <= xact.req_meta_data &
                                      ( {`UPLI_MAX_REQ_META_DATA_WIDTH{1'b1}} >>
                                       (`UPLI_MAX_REQ_META_DATA_WIDTH - cfg.req_meta_data_width));
  `ORIG_DRV_CB.req_vc              <= xact.req_vc &
                                      ({`UPLI_MAX_REQ_VC_WIDTH{1'b1}} >>
                                       (`UPLI_MAX_REQ_VC_WIDTH - cfg.req_vc_width));
  `ORIG_DRV_CB.req_pool            <= xact.req_pool;
  `ORIG_DRV_CB.req_valid           <= 1'b1;
  `ORIG_DRV_CB.req_vld_parity      <= 1'b1 ^ parity_inj(UPLI_PAR_REQ_VLD);   // [parity]
  `ORIG_DRV_CB.req_addr_parity     <= req_addr_parity(xact) ^ parity_inj(UPLI_PAR_REQ_ADDR);
  `ORIG_DRV_CB.req_parity          <= req_ctrl_parity(xact) ^ parity_inj(UPLI_PAR_REQ);
endtask: drive_request

// ==================================================================
task ualink_upli_orignator_active_common::drive_orig_data_channel();
  // [orig-data] data driven from drive_req_channel() via drive_orig_data_beat(),
  // so beat 0 is always in the same cycle as ReqVld. Nothing to do here.
endtask: drive_orig_data_channel

// ==================================================================
task ualink_upli_orignator_active_common::drive_wr_rsp_credits();
  // [p2p] Releases cfg.max_number_of_pool_wr_rsp_credit[p] Pool credits and
  // [spec-fix] cfg.max_number_of_vc_wr_rsp_credit[p][vc] VC credits on every port p of the
  // station, then WrRspCreditInitDone of these ports.
  // [credit-ret] Then gives back one WrRsp credit per WrRsp received, on the same
  // port and as the same Pool/VC credit, up to 4 per port per cycle.
  int init_q[4][$];   // [spec-fix] initial credits still to be released, per port
  bit [`UPLI_MAX_WR_RSP_CREDIT_VLD_WIDTH-1:0]       vld;
  bit [`UPLI_MAX_WR_RSP_CREDIT_VLD_WIDTH-1:0]       pool;
  bit [`UPLI_MAX_WR_RSP_CREDIT_PORT0_VC_WIDTH-1:0]  vc[`UPLI_MAX_WR_RSP_CREDIT_VLD_WIDTH];
  bit [`UPLI_MAX_WR_RSP_CREDIT_PORT0_NUM_WIDTH-1:0] num[`UPLI_MAX_WR_RSP_CREDIT_VLD_WIDTH];

  wait (is_orig_if_handshake_done == 1);   // these credits travel on the Orig->Comp connection
  @(`ORIG_DRV_CB);
  // [spec-fix] first the Pool credits, then the VC credits of VC 0..3
  for (int p = 0; p < cfg.num_ports(); p++) begin   // [ports]
    repeat (cfg.max_number_of_pool_wr_rsp_credit[p]) init_q[p].push_back(credit_ret_entry(1'b1, 2'd0));
    for (int v = 0; v < 2**`UPLI_MAX_REQ_VC_WIDTH; v++)
      repeat (cfg.max_number_of_vc_wr_rsp_credit[p][v]) init_q[p].push_back(credit_ret_entry(1'b0, v));
  end
  vld  = '0;                   // [parity] all ports are driven, never X
  pool = '0;
  vc   = '{default: 2'd0};
  num  = '{default: 2'd0};
  while (init_q[0].size() + init_q[1].size() + init_q[2].size() + init_q[3].size() > 0) begin
    for (int p = 0; p < 4; p++)
      next_credit_return(init_q[p], vld[p], pool[p], vc[p], num[p]);   // up to 4 per clock and port
    drive_wr_rsp_credit_bus(vld, pool, vc, num);
    @(`ORIG_DRV_CB);
  end
  vc  = '{default: 2'd0};
  num = '{default: 2'd0};
  drive_wr_rsp_credit_bus(4'b0000, 4'b0000, vc, num);   // [parity]
  `ORIG_DRV_CB.wr_rsp_credit_init_done <= cfg.port_mask();   // stays high until reset

  if (!cfg.credit_return) return;
  forever begin
    @(`ORIG_DRV_CB);
    for (int p = 0; p < `UPLI_MAX_WR_RSP_CREDIT_VLD_WIDTH; p++)
      next_credit_return(wr_rsp_credit_ret_q[p], vld[p], pool[p], vc[p], num[p]);
    drive_wr_rsp_credit_bus(vld, pool, vc, num);   // [parity]
    if (vld != 0)
      `uvm_info("UPLI_CREDIT_RET", $sformatf("%s returns WrRsp credit(s): vld=%b pool=%b port0 num=%0d",
                driver.get_full_name(), vld, pool, num[0] + 1), UVM_HIGH)
  end
endtask: drive_wr_rsp_credits


// ==================================================================
task ualink_upli_orignator_active_common::drive_rd_rsp_credits();
  // [p2p] Releases cfg.max_number_of_pool_rd_rsp_credit[p] Pool credits and
  // [spec-fix] cfg.max_number_of_vc_rd_rsp_credit[p][vc] VC credits on every port p of the
  // station, then RdRspCreditInitDone of these ports.
  // [credit-ret] Then gives back one RdRsp credit per RdRsp beat received, on the
  // same port and as the same Pool/VC credit, up to 4 per port per cycle.
  int init_q[4][$];   // [spec-fix] initial credits still to be released, per port
  bit [`UPLI_MAX_RD_RSP_CREDIT_VLD_WIDTH-1:0]       vld;
  bit [`UPLI_MAX_RD_RSP_CREDIT_VLD_WIDTH-1:0]       pool;
  bit [`UPLI_MAX_RD_RSP_CREDIT_PORT0_VC_WIDTH-1:0]  vc[`UPLI_MAX_RD_RSP_CREDIT_VLD_WIDTH];
  bit [`UPLI_MAX_RD_RSP_CREDIT_PORT0_NUM_WIDTH-1:0] num[`UPLI_MAX_RD_RSP_CREDIT_VLD_WIDTH];

  wait (is_orig_if_handshake_done == 1);   // these credits travel on the Orig->Comp connection
  @(`ORIG_DRV_CB);
  // [spec-fix] first the Pool credits, then the VC credits of VC 0..3
  for (int p = 0; p < cfg.num_ports(); p++) begin   // [ports]
    repeat (cfg.max_number_of_pool_rd_rsp_credit[p]) init_q[p].push_back(credit_ret_entry(1'b1, 2'd0));
    for (int v = 0; v < 2**`UPLI_MAX_REQ_VC_WIDTH; v++)
      repeat (cfg.max_number_of_vc_rd_rsp_credit[p][v]) init_q[p].push_back(credit_ret_entry(1'b0, v));
  end
  vld  = '0;                   // [parity] all ports are driven, never X
  pool = '0;
  vc   = '{default: 2'd0};
  num  = '{default: 2'd0};
  while (init_q[0].size() + init_q[1].size() + init_q[2].size() + init_q[3].size() > 0) begin
    for (int p = 0; p < 4; p++)
      next_credit_return(init_q[p], vld[p], pool[p], vc[p], num[p]);   // up to 4 per clock and port
    drive_rd_rsp_credit_bus(vld, pool, vc, num);
    @(`ORIG_DRV_CB);
  end
  vc  = '{default: 2'd0};
  num = '{default: 2'd0};
  drive_rd_rsp_credit_bus(4'b0000, 4'b0000, vc, num);   // [parity]
  `ORIG_DRV_CB.rd_rsp_credit_init_done <= cfg.port_mask();   // stays high until reset

  if (!cfg.credit_return) return;
  forever begin
    @(`ORIG_DRV_CB);
    for (int p = 0; p < `UPLI_MAX_RD_RSP_CREDIT_VLD_WIDTH; p++)
      next_credit_return(rd_rsp_credit_ret_q[p], vld[p], pool[p], vc[p], num[p]);
    drive_rd_rsp_credit_bus(vld, pool, vc, num);   // [parity]
    if (vld != 0)
      `uvm_info("UPLI_CREDIT_RET", $sformatf("%s returns RdRsp credit(s): vld=%b pool=%b port0 num=%0d",
                driver.get_full_name(), vld, pool, num[0] + 1), UVM_HIGH)
  end
endtask: drive_rd_rsp_credits


// ==================================================================
function bit ualink_upli_orignator_active_common::check_credit_to_send_req(ualink_upli_orignator_transaction xact);

  // [credit-init] spec 2.6: nothing is sent on a port before the initial credit
  // release of the channel is complete. A Read needs the Request channel; a Write
  // (also a Write Message) or Atomic also needs the OrigData channel, because its beat 0 goes with ReqVld.
  if (!credit_init_ok(upli_req_channel_credit_init_complete, xact.req_port_id)) return 0;
  if (xact.has_orig_data() &&
      !credit_init_ok(upli_orig_data_channel_credit_init_complete, xact.req_port_id)) return 0;

  // read request only need request channel credit
  if(!xact.has_orig_data()) begin   // [spec-fix] same rule as drive_req_channel
    // If request use pool credit then check pool credits
    if(xact.is_req_pool()) begin
      if(upli_req_channel_credit_pool[xact.req_port_id] > 0) begin
        upli_req_channel_credit_pool[xact.req_port_id]--;
        return 1;
      end
    end
    // Check credit for requesting VC
    else begin
      if (upli_req_channel_credit_vc[xact.req_port_id][xact.req_vc] > 0) begin
        upli_req_channel_credit_vc[xact.req_port_id][xact.req_vc]--;
        return 1;
      end
    end
  // Write and Atomic request require request channel and orignator data channel credits
  end else begin
    // If request use pool credit then check pool credits
    if(xact.is_req_pool()) begin
      if((upli_req_channel_credit_pool[xact.req_port_id] > 0) &&
      (upli_orig_data_channel_credit_pool[xact.req_port_id] >= (xact.req_num_beats + 1))) begin
        upli_req_channel_credit_pool[xact.req_port_id]--;
        upli_orig_data_channel_credit_pool[xact.req_port_id] -= (xact.req_num_beats + 1);
        return 1;
      end
    end
    // Check credit for requesting VC
    else begin
      if ((upli_req_channel_credit_vc[xact.req_port_id][xact.req_vc] > 0 ) &&
      (upli_orig_data_channel_credit_vc[xact.req_port_id][xact.req_vc] >= (xact.req_num_beats + 1))) begin
        upli_req_channel_credit_vc[xact.req_port_id][xact.req_vc]--;
        upli_orig_data_channel_credit_vc[xact.req_port_id][xact.req_vc] -= (xact.req_num_beats + 1);
        return 1;
      end
    end
  end

  // Return 0 to indicate no suffecient credit to drive this transaction.
  return 0;

endfunction: check_credit_to_send_req

// ==================================================================
function int unsigned ualink_upli_orignator_active_common::num_orig_data_beats(ualink_upli_orignator_transaction xact);
  int unsigned nbeats = xact.orig_data.size();
  // [spec-fix] a Write Message without content still has its beats, all zeros (table 2-7)
  if (nbeats == 0 && xact.is_write_message_cmd()) nbeats = xact.req_num_beats + 1;

  if (nbeats == 0)
    `uvm_error("UPLI_ORIG_DATA", $sformatf("Write/Atomic ReqTag=0x%0h has no OrigData beats; only the Request is driven", xact.req_tag))
  else if (nbeats != xact.req_num_beats + 1)
    `uvm_warning("UPLI_ORIG_DATA", $sformatf("ReqTag=0x%0h: ReqNumBeats=%0d (=%0d beats) but %0d OrigData beats given", xact.req_tag, xact.req_num_beats, xact.req_num_beats+1, nbeats))
  return nbeats;
endfunction: num_orig_data_beats

// ==================================================================
task ualink_upli_orignator_active_common::drive_orig_data_beat(ualink_upli_orignator_transaction xact, int unsigned b, int unsigned nbeats);
  bit [`UPLI_MAX_ORIG_DATA_WIDTH-1:0]        data;       // [parity]
  bit [(`UPLI_MAX_ORIG_DATA_WIDTH/8)-1:0]    be;
  bit [`UPLI_MAX_ORIG_DATA_PARITY_WIDTH-1:0] data_par;
  bit [`UPLI_MAX_ORIG_DATA_OFFSET_WIDTH-1:0] offset;
  bit last, err;
  ualink_upli_data_beat beat;   // [callback]

  data   = (b < xact.orig_data.size()) ? xact.orig_data[b] : '0;   // [spec-fix]
  be     = (b < xact.orig_data_byte_en.size()) ? xact.orig_data_byte_en[b] : {64{1'b1}};
  offset = b;
  last   = (b == nbeats-1);
  err    = (xact.orig_data_beat_err != 0) ? xact.orig_data_beat_err[offset] : xact.orig_data_error;   // [parity]
  beat = new();   // [callback]
  beat.index      = b;
  beat.data       = data;
  beat.byte_en    = be;
  beat.offset     = offset;
  beat.last       = last;
  beat.data_error = err;
  driver.cb_pre_data_beat(xact, beat);
  data   = beat.data;
  be     = beat.byte_en;
  offset = beat.offset;
  last   = beat.last;
  err    = beat.data_error;
  `ORIG_DRV_CB.orig_data_port_id <= xact.req_port_id;   // same port as the Request
  `ORIG_DRV_CB.orig_data         <= data;
  `ORIG_DRV_CB.orig_data_byte_en <= be;
  `ORIG_DRV_CB.orig_data_offset  <= offset;
  `ORIG_DRV_CB.orig_data_last    <= last;
  `ORIG_DRV_CB.orig_data_error   <= err;
  `ORIG_DRV_CB.orig_data_vc      <= xact.req_vc;        // data inherits the Request VC
  `ORIG_DRV_CB.orig_data_pool    <= xact.req_pool;      // and its Pool/VC credit type
  `ORIG_DRV_CB.orig_data_vld     <= 1'b1;
  // [parity] all 64 bytes count, also those with ByteEn = 0
  for (int i = 0; i < `UPLI_MAX_ORIG_DATA_PARITY_WIDTH; i++) data_par[i] = ^data[64*i +: 64];
  if (parity_inj(UPLI_PAR_ORIG_DATA)) data_par ^= 1 << $urandom_range(`UPLI_MAX_ORIG_DATA_PARITY_WIDTH-1);
  `ORIG_DRV_CB.orig_data_vld_parity     <= 1'b1 ^ parity_inj(UPLI_PAR_ORIG_DATA_VLD);
  `ORIG_DRV_CB.orig_data_parity         <= data_par;
  `ORIG_DRV_CB.orig_data_byte_en_parity <= (^be) ^ parity_inj(UPLI_PAR_ORIG_DATA_BYTE_EN);
  `ORIG_DRV_CB.orig_data_fields_parity  <= (^{last, err, offset, xact.req_port_id, xact.req_vc})
                                           ^ parity_inj(UPLI_PAR_ORIG_DATA_FIELDS);
endtask: drive_orig_data_beat

// ==================================================================
// [p2p] collect_wr_responses: one transaction per WrRsp beat
task ualink_upli_orignator_active_common::collect_wr_responses();
  ualink_upli_orignator_transaction r;
  forever begin
    @(`ORIG_MON_CB);
    if (`ORIG_MON_CB.wr_rsp_vld === 1'b1 && !rx_drop()) begin   // [parity]
      r = ualink_upli_orignator_transaction::type_id::create("rx_wr_rsp");
      r.wr_rsp_vld             = 1;
      r.wr_rsp_port_id         = `ORIG_MON_CB.wr_rsp_port_id;
      r.wr_rsp_auth_tag        = `ORIG_MON_CB.wr_rsp_auth_tag;
      r.wr_rsp_src_phys_acc_id = `ORIG_MON_CB.wr_rsp_src_phys_acc_id;
      r.wr_rsp_dst_phys_acc_id = `ORIG_MON_CB.wr_rsp_dst_phys_acc_id;
      r.wr_rsp_tag             = `ORIG_MON_CB.wr_rsp_tag;
      r.wr_rsp_status          = `ORIG_MON_CB.wr_rsp_status;
      r.wr_rsp_vc              = `ORIG_MON_CB.wr_rsp_vc;
      r.wr_rsp_pool            = `ORIG_MON_CB.wr_rsp_pool;
      `uvm_info("UPLI_ORIG_RX", $sformatf("%s received WrRsp Tag=0x%0h Status=%0d",
                driver.get_full_name(), r.wr_rsp_tag, r.wr_rsp_status), UVM_LOW)
      if (driver.cb_post_receive(r)) driver.rsp_out_ap.write(r);   // [callback]
    end
  end
endtask: collect_wr_responses

// ==================================================================
// [p2p] collect_rd_responses: one transaction per RdRsp burst (all beats up to RdRspLast)
task ualink_upli_orignator_active_common::collect_rd_responses();
  ualink_upli_orignator_transaction cur[4];   // [ports] one burst per port can be in progress
  ualink_upli_orignator_transaction r;
  bit [1:0] p;
  upli_parity_vec_t errs;   // [parity]
  int n;
  forever begin
    @(`ORIG_MON_CB);
    if (`ORIG_MON_CB.rd_rsp_vld === 1'b1 && !rx_drop()) begin   // [parity]
      p = `ORIG_MON_CB.rd_rsp_port_id;
      r = cur[p];
      if (r == null) begin
        r = ualink_upli_orignator_transaction::type_id::create("rx_rd_rsp");
        r.rd_rsp_vld             = 1;
        r.rd_rsp_port_id         = `ORIG_MON_CB.rd_rsp_port_id;
        r.rd_rsp_auth_tag        = `ORIG_MON_CB.rd_rsp_auth_tag;
        r.rd_rsp_src_phys_acc_id = `ORIG_MON_CB.rd_rsp_src_phys_acc_id;
        r.rd_rsp_dst_phys_acc_id = `ORIG_MON_CB.rd_rsp_dst_phys_acc_id;
        r.rd_rsp_tag             = `ORIG_MON_CB.rd_rsp_tag;
        r.rd_rsp_num_beats       = `ORIG_MON_CB.rd_rsp_num_beats;
        r.rd_rsp_status          = `ORIG_MON_CB.rd_rsp_status;
        r.rd_rsp_vc              = `ORIG_MON_CB.rd_rsp_vc;
        r.rd_rsp_pool            = `ORIG_MON_CB.rd_rsp_pool;
        r.rd_rsp_data            = new[0];
        cur[p] = r;
      end
      n = r.rd_rsp_data.size();
      r.rd_rsp_data = new[n+1](r.rd_rsp_data);
      r.rd_rsp_data[n] = `ORIG_MON_CB.rd_rsp_data;
      // [parity] poisoned by the sender, or here because of a parity error (spec 3.1.4.1)
      errs = rx_parity_errs();
      if (`ORIG_MON_CB.rd_rsp_data_error || errs[UPLI_PAR_RD_RSP_DATA]) begin
        r.rd_rsp_data_error = 1;
        r.rd_rsp_data_beat_err[n[1:0]] = 1'b1;
      end
      if (`ORIG_MON_CB.rd_rsp_last === 1'b1) begin
        r.rd_rsp_last = 1;
        `uvm_info("UPLI_ORIG_RX", $sformatf("%s received RdRsp Tag=0x%0h Status=%0d with %0d data beat(s)",
                  driver.get_full_name(), r.rd_rsp_tag, r.rd_rsp_status, r.rd_rsp_data.size()), UVM_LOW)
        if (driver.cb_post_receive(r)) driver.rsp_out_ap.write(r);   // [callback]
        cur[p] = null;
      end
    end
  end
endtask: collect_rd_responses

// ==================================================================
// [credit-ret] track_consumed_credits: every WrRsp and every RdRsp beat received
// used one credit; queue it to be given back on the same port with the beat's
// Pool bit and VC.
task ualink_upli_orignator_active_common::track_consumed_credits();
  forever begin
    @(`ORIG_MON_CB);
    if (cfg.credit_return && !rx_drop()) begin   // [parity]
      if (`ORIG_MON_CB.wr_rsp_vld === 1'b1)
        wr_rsp_credit_ret_q[`ORIG_MON_CB.wr_rsp_port_id].push_back(
          credit_ret_entry(`ORIG_MON_CB.wr_rsp_pool, `ORIG_MON_CB.wr_rsp_vc));   // [credit-init]
      if (`ORIG_MON_CB.rd_rsp_vld === 1'b1)
        rd_rsp_credit_ret_q[`ORIG_MON_CB.rd_rsp_port_id].push_back(
          credit_ret_entry(`ORIG_MON_CB.rd_rsp_pool, `ORIG_MON_CB.rd_rsp_vc));   // [credit-init]
    end
  end
endtask: track_consumed_credits

// ==================================================================
// [parity] One cycle of the wr_rsp credit bus, all four ports, with its parity.
task ualink_upli_orignator_active_common::drive_wr_rsp_credit_bus(bit [3:0] vld, bit [3:0] pool, bit [1:0] vc[4], bit [1:0] num[4]);
  if (vld != 0) cb_credit(UPLI_CREDIT_WR_RSP, vld, pool, vc, num);   // [callback]
  `ORIG_DRV_CB.wr_rsp_credit_vld        <= vld;
  `ORIG_DRV_CB.wr_rsp_credit_pool       <= pool;
  `ORIG_DRV_CB.wr_rsp_credit_port0_vc   <= vc[0];
  `ORIG_DRV_CB.wr_rsp_credit_port1_vc   <= vc[1];
  `ORIG_DRV_CB.wr_rsp_credit_port2_vc   <= vc[2];
  `ORIG_DRV_CB.wr_rsp_credit_port3_vc   <= vc[3];
  `ORIG_DRV_CB.wr_rsp_credit_port0_num  <= num[0];
  `ORIG_DRV_CB.wr_rsp_credit_port1_num  <= num[1];
  `ORIG_DRV_CB.wr_rsp_credit_port2_num  <= num[2];
  `ORIG_DRV_CB.wr_rsp_credit_port3_num  <= num[3];
  `ORIG_DRV_CB.wr_rsp_credit_vld_parity <= (^vld) ^ parity_inj(UPLI_PAR_WR_RSP_CREDIT_VLD, vld != 0);
  `ORIG_DRV_CB.wr_rsp_credit_parity     <= (^{pool, vc[0], vc[1], vc[2], vc[3], num[0], num[1], num[2], num[3]})
                                          ^ parity_inj(UPLI_PAR_WR_RSP_CREDIT, vld != 0);
endtask: drive_wr_rsp_credit_bus

// ==================================================================
// [parity] One cycle of the rd_rsp credit bus, all four ports, with its parity.
task ualink_upli_orignator_active_common::drive_rd_rsp_credit_bus(bit [3:0] vld, bit [3:0] pool, bit [1:0] vc[4], bit [1:0] num[4]);
  if (vld != 0) cb_credit(UPLI_CREDIT_RD_RSP, vld, pool, vc, num);   // [callback]
  `ORIG_DRV_CB.rd_rsp_credit_vld        <= vld;
  `ORIG_DRV_CB.rd_rsp_credit_pool       <= pool;
  `ORIG_DRV_CB.rd_rsp_credit_port0_vc   <= vc[0];
  `ORIG_DRV_CB.rd_rsp_credit_port1_vc   <= vc[1];
  `ORIG_DRV_CB.rd_rsp_credit_port2_vc   <= vc[2];
  `ORIG_DRV_CB.rd_rsp_credit_port3_vc   <= vc[3];
  `ORIG_DRV_CB.rd_rsp_credit_port0_num  <= num[0];
  `ORIG_DRV_CB.rd_rsp_credit_port1_num  <= num[1];
  `ORIG_DRV_CB.rd_rsp_credit_port2_num  <= num[2];
  `ORIG_DRV_CB.rd_rsp_credit_port3_num  <= num[3];
  `ORIG_DRV_CB.rd_rsp_credit_vld_parity <= (^vld) ^ parity_inj(UPLI_PAR_RD_RSP_CREDIT_VLD, vld != 0);
  `ORIG_DRV_CB.rd_rsp_credit_parity     <= (^{pool, vc[0], vc[1], vc[2], vc[3], num[0], num[1], num[2], num[3]})
                                          ^ parity_inj(UPLI_PAR_RD_RSP_CREDIT, vld != 0);
endtask: drive_rd_rsp_credit_bus

// ==================================================================
// [parity] ReqParity covers these fields (spec table 2-2). ReqPool, ReqASI and
// ReqAuthTag are not in the list, so no parity signal protects them.
function bit ualink_upli_orignator_active_common::req_ctrl_parity(ualink_upli_orignator_transaction xact);
  bit p;
  p = 1'b0;
  p ^= ^(xact.req_tag              & ({`UPLI_MAX_REQ_TAG_WIDTH{1'b1}} >> (`UPLI_MAX_REQ_TAG_WIDTH - cfg.req_tag_width)));
  p ^= ^(xact.req_len              & ({`UPLI_MAX_REQ_LEN_WIDTH{1'b1}} >> (`UPLI_MAX_REQ_LEN_WIDTH - cfg.req_len_width)));
  p ^= ^(xact.req_attr             & ({`UPLI_MAX_REQ_ATTR_WIDTH{1'b1}} >> (`UPLI_MAX_REQ_ATTR_WIDTH - cfg.req_attr_width)));
  p ^= ^(xact.req_cmd              & ({`UPLI_MAX_REQ_CMD_WIDTH{1'b1}} >> (`UPLI_MAX_REQ_CMD_WIDTH - cfg.req_cmd_width)));
  p ^= ^(xact.req_meta_data        & ({`UPLI_MAX_REQ_META_DATA_WIDTH{1'b1}} >> (`UPLI_MAX_REQ_META_DATA_WIDTH - cfg.req_meta_data_width)));
  p ^= ^(xact.req_vc               & ({`UPLI_MAX_REQ_VC_WIDTH{1'b1}} >> (`UPLI_MAX_REQ_VC_WIDTH - cfg.req_vc_width)));
  p ^= ^(xact.req_src_phys_acc_id  & ({`UPLI_MAX_REQ_SRC_PHYS_ACC_ID_WIDTH{1'b1}} >> (`UPLI_MAX_REQ_SRC_PHYS_ACC_ID_WIDTH - cfg.req_src_phys_acc_id_width)));
  p ^= ^(xact.req_dst_phys_acc_id  & ({`UPLI_MAX_REQ_DST_PHYS_ACC_ID_WIDTH{1'b1}} >> (`UPLI_MAX_REQ_DST_PHYS_ACC_ID_WIDTH - cfg.req_dst_phys_acc_id_width)));
  p ^= ^(xact.req_port_id          & ({`UPLI_MAX_REQ_PORT_ID_WIDTH{1'b1}} >> (`UPLI_MAX_REQ_PORT_ID_WIDTH - cfg.req_port_id_width)));
  p ^= ^(xact.req_num_beats        & ({`UPLI_MAX_REQ_NUM_BEATS_WIDTH{1'b1}} >> (`UPLI_MAX_REQ_NUM_BEATS_WIDTH - cfg.req_num_beats_width)));
  return p;
endfunction: req_ctrl_parity

// ==================================================================
function bit ualink_upli_orignator_active_common::req_addr_parity(ualink_upli_orignator_transaction xact);
  return ^(xact.req_addr & ({`UPLI_MAX_REQ_ADDR_WIDTH{1'b1}} >> (`UPLI_MAX_REQ_ADDR_WIDTH - cfg.req_addr_width)));
endfunction: req_addr_parity

`endif // UALINK_UPLI_ORIGNATOR_ACTIVE_COMMON_SV
