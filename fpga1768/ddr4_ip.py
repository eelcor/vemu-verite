#!/usr/bin/env python3
"""Laat Quartus de DDR4-regelaar (Intel EMIF) voor het bovenste kanaal van de 1768 maken: ddr4_ip.py <map met quartus> <uitvoermap>

Kaart: 5 x SK hynix H5AN4G6NAFR-UHC (4 Gbit x16), 72 datalijnen, referentieklok 266,667 MHz (Y4), dus hooguit DDR4-2133.
De instellingen komen uit github.com/KiritakeKumi/MS1768-Arria10-BasePackage (MIT) en github.com/tow3rs/catapult-v3-smartnic-re, door hen op
de kaart getoetst. Anders dan daar: geen ECC (kortere wachttijd, byte-schrijven via DM) en geen meetaansluiting. De regelaar geeft dan woorden
van 8 x 72 = 576 bits; wij gebruiken er 512 van. De gemaakte bestanden zijn van Altera: niet meeleveren, steeds zelf maken."""
import os, subprocess, sys

P = """PROTOCOL_ENUM=PROTOCOL_DDR4 PHY_DDR4_CONFIG_ENUM=CONFIG_PHY_AND_HARD_CTRL PHY_DDR4_MEM_CLK_FREQ_MHZ=1066.667 PHY_DDR4_DEFAULT_REF_CLK_FREQ=false
PHY_DDR4_USER_REF_CLK_FREQ_MHZ=266.667 PHY_DDR4_RATE_ENUM=RATE_QUARTER PHY_DDR4_IO_VOLTAGE=1.2 PHY_DDR4_DEFAULT_IO=true PHY_DDR4_REF_CLK_JITTER_PS=10.0
MEM_DDR4_FORMAT_ENUM=MEM_FORMAT_DISCRETE MEM_DDR4_DQ_WIDTH=72 MEM_DDR4_DQ_PER_DQS=8 MEM_DDR4_DISCRETE_CS_WIDTH=1 MEM_DDR4_CK_WIDTH=1
MEM_DDR4_ROW_ADDR_WIDTH=15 MEM_DDR4_COL_ADDR_WIDTH=10 MEM_DDR4_BANK_ADDR_WIDTH=2 MEM_DDR4_BANK_GROUP_WIDTH=1 MEM_DDR4_DM_EN=true
MEM_DDR4_READ_DBI=true MEM_DDR4_WRITE_DBI=false MEM_DDR4_ALERT_PAR_EN=true MEM_DDR4_ALERT_N_DQS_GROUP=0 MEM_DDR4_DRV_STR_ENUM=DDR4_DRV_STR_RZQ_7
MEM_DDR4_RTT_NOM_ENUM=DDR4_RTT_NOM_RZQ_4 MEM_DDR4_READ_PREAMBLE=2 MEM_DDR4_WRITE_PREAMBLE=1 MEM_DDR4_USE_DEFAULT_ODT=true
MEM_DDR4_SPEEDBIN_ENUM=DDR4_SPEEDBIN_2133 MEM_DDR4_TCL=15 MEM_DDR4_WTCL=11 MEM_DDR4_TCCD_L_CYC=6 MEM_DDR4_TCCD_S_CYC=4 MEM_DDR4_TDIVW_DJ_CYC=0.1
MEM_DDR4_TDIVW_TOTAL_UI=0.2 MEM_DDR4_TDQSCK_PS=180 MEM_DDR4_TDQSQ_UI=0.16 MEM_DDR4_TDQSS_CYC=0.27 MEM_DDR4_TDSH_CYC=0.18 MEM_DDR4_TDSS_CYC=0.18
MEM_DDR4_TDVWP_UI=0.69 MEM_DDR4_TFAW_NS=30.0 MEM_DDR4_TIH_DC_MV=75 MEM_DDR4_TIH_PS=95 MEM_DDR4_TINIT_US=500 MEM_DDR4_TIS_AC_MV=100 MEM_DDR4_TIS_PS=60
MEM_DDR4_TMRD_CK_CYC=8 MEM_DDR4_TQH_UI=0.76 MEM_DDR4_TQSH_CYC=0.38 MEM_DDR4_TRAS_NS=33.0 MEM_DDR4_TRCD_NS=14.06 MEM_DDR4_TREFI_US=7.8
MEM_DDR4_TRFC_NS=260.0 MEM_DDR4_TRP_NS=14.06 MEM_DDR4_TRRD_L_CYC=7 MEM_DDR4_TRRD_S_CYC=6 MEM_DDR4_TWLH_PS=125.0 MEM_DDR4_TWLS_PS=125.0
MEM_DDR4_TWR_NS=15.0 MEM_DDR4_TWTR_L_CYC=8 MEM_DDR4_TWTR_S_CYC=3 MEM_DDR4_VDIVW_TOTAL=136
CTRL_DDR4_ECC_EN=false CTRL_DDR4_REORDER_EN=true CTRL_DDR4_STARVE_LIMIT=10 CTRL_DDR4_AUTO_POWER_DOWN_EN=false
BOARD_DDR4_USE_DEFAULT_ISI_VALUES=true BOARD_DDR4_USE_DEFAULT_SLEW_RATES=true BOARD_DDR4_IS_SKEW_WITHIN_DQS_DESKEWED=true
BOARD_DDR4_IS_SKEW_WITHIN_AC_DESKEWED=false BOARD_DDR4_MAX_CK_DELAY_NS=0.6 BOARD_DDR4_MAX_DQS_DELAY_NS=0.6 BOARD_DDR4_SKEW_BETWEEN_DQS_NS=0.02
BOARD_DDR4_DQS_TO_CK_SKEW_NS=0.02 BOARD_DDR4_AC_TO_CK_SKEW_NS=0.0 BOARD_DDR4_PKG_BRD_SKEW_WITHIN_AC_NS=0.02 BOARD_DDR4_BRD_SKEW_WITHIN_DQS_NS=0.02
DIAG_DDR4_EXPORT_SEQ_AVALON_SLAVE=CAL_DEBUG_EXPORT_MODE_DISABLED DIAG_DDR4_EX_DESIGN_ISSP_EN=false""".split()


def main():
    qsys, uit = os.path.join(sys.argv[1], "..", "qsys", "bin"), os.path.abspath(sys.argv[2]); os.makedirs(uit, exist_ok=True)
    subprocess.run([os.path.join(qsys, "ip-deploy"), "--component-name=altera_emif", "--output-name=emif", "--family=Arria 10", "--part=10AXF40AA",
                    "--output-directory=" + uit] + ["--component-parameter=" + p for p in P], check=True)
    subprocess.run([os.path.join(qsys, "qsys-generate"), os.path.join(uit, "emif.ip"), "--synthesis=VERILOG", "--family=Arria 10", "--part=10AXF40AA",
                    "--output-directory=" + os.path.join(uit, "emif")], check=True)


if __name__ == "__main__": main()
