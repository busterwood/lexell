#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
cd "$root"
if [ ! -x ./lexell/compiler/out/lxlc ]; then
    ./lexell/compiler/build.sh
fi
mkdir -p lexui/out
python3 lexui/tools/gen_web_assets.py
./lexell/compiler/out/lxlc -L lexui/host/plat_linux lexui/host/main.lxl -O -o lexui/out/lexui-host
./lexell/compiler/out/lxlc -L lexui/host/plat_headless lexui/host/main.lxl -O -o lexui/out/lexui-host-headless
./lexell/compiler/out/lxlc -L lexui/host/plat_lexkernel lexui/host/main.lxl -O -o lexui/out/lexui-host-lexkernel
./lexell/compiler/out/lxlc -L lexui/host/plat_win64 lexui/host/main.lxl --target win64 -O -o lexui/out/lexui-host.exe
./lexell/compiler/out/lxlc -L lexui/host/plat_linux lexui/tools/lexui_ctl.lxl -O -o lexui/out/lexui-ctl
./lexell/compiler/out/lxlc -L lexui/host/plat_win64 lexui/tools/lexui_ctl.lxl --target win64 -O -o lexui/out/lexui-ctl.exe
./lexell/compiler/out/lxlc -L lexui/host/plat_headless lexui/tests/phase1_grid_headless.lxl -O -o lexui/out/phase1_grid_headless
./lexell/compiler/out/lxlc -L lexui/host/plat_headless lexui/tests/phase2_layout_headless.lxl -O -o lexui/out/phase2_layout_headless
./lexell/compiler/out/lxlc -L lexui/host/plat_headless lexui/tests/phase2_mux_headless.lxl -O -o lexui/out/phase2_mux_headless
./lexell/compiler/out/lxlc -L lexui/host/plat_headless lexui/tests/phase4_protocol_headless.lxl -O -o lexui/out/phase4_protocol_headless
./lexell/compiler/out/lxlc -L lexui/host/plat_linux lexui/tests/phase4_live_client.lxl -O -o lexui/out/phase4_live_client
./lexell/compiler/out/lxlc -L lexui/host/plat_win64 lexui/tests/phase4_live_client.lxl --target win64 -O -o lexui/out/phase4_live_client.exe
./lexell/compiler/out/lxlc -L lexui/host/plat_headless lexui/tests/phase5_ui_headless.lxl -O -o lexui/out/phase5_ui_headless
./lexell/compiler/out/lxlc -L lexui/host/plat_linux lexui/tests/phase5_live_app.lxl -O -o lexui/out/phase5_live_app
./lexell/compiler/out/lxlc -L lexui/host/plat_win64 lexui/tests/phase5_live_app.lxl --target win64 -O -o lexui/out/phase5_live_app.exe
./lexell/compiler/out/lxlc -L lexui/host/plat_linux lexui/apps/lexui_workbench.lxl -O -o lexui/out/lexui_workbench
./lexell/compiler/out/lxlc -L lexui/host/plat_linux lexui/apps/lexui_htop.lxl -O -o lexui/out/lexui_htop
./lexell/compiler/out/lxlc -L lexui/host/plat_linux lexui/apps/lexui_lxa.lxl -O -o lexui/out/lexui_lxa
./lexell/compiler/out/lxlc -L lexui/host/plat_linux lexui/apps/lexui_taskman.lxl -O -o lexui/out/taskman
./lexell/compiler/out/lxlc -L lexui/host/plat_win64 lexui/apps/lexui_workbench.lxl --target win64 -O -o lexui/out/lexui_workbench.exe
./lexell/compiler/out/lxlc -L lexui/host/plat_lexkernel lexui/apps/lexui_taskman.lxl -O -o lexui/out/taskman-lexkernel
./lexell/compiler/out/lxlc -L lexui/host/plat_lexkernel lexui/apps/lexui_htop.lxl -O -o lexui/out/htop-lexkernel
./lexell/compiler/out/lxlc -L lexui/host/plat_lexkernel lexui/apps/lexui_lxa.lxl -O -o lexui/out/lxa-lexkernel
./lexell/compiler/out/lxlc -L lexui/host/plat_headless -L lexui/host lexell/tests/lexdesk_raster_test.lxl -O -o lexui/out/lexdesk_raster_test
./lexell/compiler/out/lxlc -L lexui/host/plat_headless lexui/tests/phase6_workbench_headless.lxl -O -o lexui/out/phase6_workbench_headless
./lexell/compiler/out/lxlc -L lexui/host/plat_headless lexui/tests/spec04_grid_headless.lxl -O -o lexui/out/spec04_grid_headless
./lexell/compiler/out/lxlc -L lexui/host/plat_headless lexui/tests/htop_ui_headless.lxl -O -o lexui/out/htop_ui_headless
./lexell/compiler/out/lxlc -L lexui/host/plat_headless lexui/tests/lxa_ui_headless.lxl -O -o lexui/out/lxa_ui_headless
./lexell/compiler/out/lxlc -L lexui/host/plat_headless lexui/tests/taskman_state_test.lxl -O -o lexui/out/taskman_state_test
./lexell/compiler/out/lxlc -L lexui/host/plat_linux lexui/tests/taskman_linux_test.lxl -O -o lexui/out/taskman_linux_test
./lexell/compiler/out/lxlc -L lexui/host/plat_linux lexui/tests/taskman_net_test.lxl -O -o lexui/out/taskman_net_test
./lexell/compiler/out/lxlc -L lexui/host/plat_linux lexui/tests/taskman_systemd_test.lxl -O -o lexui/out/taskman_systemd_test
./lexell/compiler/out/lxlc -L lexui/host/plat_headless lexui/tests/taskman_ui_headless.lxl -O -o lexui/out/taskman_ui_headless
./lexell/compiler/out/lxlc -L lexui/host/plat_headless lexui/tests/web_frame_headless.lxl -O -o lexui/out/web_frame_headless
./lexell/compiler/out/lxlc -L lexui/host/plat_headless lexui/tests/spec07_features_headless.lxl -O -o lexui/out/spec07_features_headless
./lexell/compiler/out/lxlc -L lexui/host/plat_headless lexui/tests/spec06_features_headless.lxl -O -o lexui/out/spec06_features_headless
./lexell/compiler/out/lxlc -L lexui/host/plat_headless lexui/tests/spec06_h3_e2e_headless.lxl -O -o lexui/out/spec06_h3_e2e_headless
./lexell/compiler/out/lxlc -L lexui/host/plat_win64 lexui/tests/phase3_win64_smoke.lxl --target win64 -O -o lexui/out/phase3_win64_smoke.exe
