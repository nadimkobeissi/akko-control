#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/wb32
cd .build/wb32
export MACOSX_DEPLOYMENT_TARGET=15.0
usb="$PWD/libusb-1.0.30/libusb"
if [[ ! -f libusb-1.0.30.tar.bz2 ]]; then
    curl -fsSL --retry 2 https://github.com/libusb/libusb/releases/download/v1.0.30/libusb-1.0.30.tar.bz2 -o libusb-1.0.30.tar.bz2
fi
echo 'fea36f34f9156400209595e300840767ab1a385ede1dc7ee893015aea9c6dbaf  libusb-1.0.30.tar.bz2' | shasum -c -a 256
if [[ ! -f "$usb/.libs/libusb-1.0.0.dylib" ]] || grep -q '^#define HAVE_PIPE2 ' "$usb/../config.h"; then
    tar -xjf libusb-1.0.30.tar.bz2
    # New SDKs expose pipe2, but the app also targets macOS 15. Use libusb's
    # pipe fallback and link from the build tree so paths can contain spaces.
    (cd libusb-1.0.30 && ac_cv_func_pipe2=no LDFLAGS=-Wl,-headerpad_max_install_names \
        ./configure --disable-static && make -j4)
fi
if [[ ! -f upstream.tar.gz ]]; then
    curl -fsSL --retry 2 https://github.com/WestberryTech/wb32-dfu-updater/archive/refs/tags/1.0.0.tar.gz -o upstream.tar.gz
fi
echo '2b1c5b5627723067168af9740cb25c5c179634e133e4ced06028462096de5699  upstream.tar.gz' | shasum -c -a 256
tar -xzf upstream.tar.gz
cd wb32-dfu-updater-1.0.0
echo '#define PROJECT_VERSION "1.0.0-akko-control"' > cmake_config.h
# The upstream prompt can time out affirmatively. Never alter device protection.
python3 - <<'PY'
from pathlib import Path
p = Path('src_common/dfufwdevice.c')
s = p.read_text()
a = s.index('extern uint8_t toolbox_mode;')
b = s.index('int fn_get_info(', a)
s = s[:a]+'''// Modified for Akko Control. Never change read protection.
void fn_unread_protection(dfu_dev_t *pdfu) {
    errx(EX_IOERR, "Read protection is enabled. No changes were made to protection.");
}
''' + s[b:]
s = s.replace('data_len = read_data_buffer[2];','''data_len = read_data_buffer[2];
  if (data_len != 13 || rsp < 16) errx(EX_PROTOCOL, "Incomplete WB32 chip data");''')
s = s.replace('if (rsp < 0)\n    errx(EX_IOERR, "DFU_CMD_READ', 'if (rsp < (int)count + 2)\n    errx(EX_IOERR, "DFU_CMD_READ')
assert 'if (rsp < (int)count + 2)' in s
p.write_text(s)
p = Path('src_common/dfufw.c')
s = p.read_text().replace('if (size < FLASH_PAGE_SIZE)', 'if (size && size < FLASH_PAGE_SIZE)')
s = s.replace('  fn_get_info(pdfu, 0x00, chip_info);','  if (fn_get_info(pdfu, 0x00, chip_info) != 13) errx(EX_IOERR, "Chip query failed");')
s = s.replace('if ((chip_id & 0x3FFF) != 0x2980)', 'if ((chip_id & 0x3FFF) != 0x2980 || flash_size != 262144)')
s = s.replace('  FILE *f;\n  uint8_t *read_buf', '''  uint8_t info[13];
  if (fn_get_info(pdfu, 0, info) != 13 || size != 262144 ||
      memcmp(info + 5, &size, 4) != 0) errx(EX_IOERR, "Unexpected WB32 flash size");
  FILE *f;
  uint8_t *read_buf''')
assert 'Unexpected WB32' in s
s = s.replace('fwrite(read_buf, 1, size, f);','if (fwrite(read_buf, 1, size, f) != size) errx(EX_IOERR, "Backup failed");')
p.write_text('// Modified for Akko Control. Check flash size and avoid writing an extra page.\n'+s)
p = Path('src_common/main.c')
s = p.read_text().replace('libusb_free_device_list(&dfu_root->dev, 1);','')
p.write_text('// Modified for Akko Control. Leave error-path device cleanup to process exit.\n'+s)
PY
clang -Os -mmacosx-version-min=15 -I. -Isrc_common -I"$usb" src_common/*.c \
    -Wl,-headerpad_max_install_names "$usb/.libs/libusb-1.0.0.dylib" -o ../wb32
cp "$usb/.libs/libusb-1.0.0.dylib" ../libusb-1.0.0.dylib
cp ../libusb-1.0.30/COPYING ../libusb-LICENSE
cp LICENSE ../Westberry-LICENSE
cd ..
chmod u+w libusb-1.0.0.dylib
install_name_tool -id @executable_path/../Frameworks/libusb-1.0.0.dylib libusb-1.0.0.dylib
dep=$(otool -L wb32 | awk '/libusb/{print $1; exit}')
install_name_tool -change "$dep" @executable_path/../Frameworks/libusb-1.0.0.dylib wb32
codesign --force --sign - libusb-1.0.0.dylib
codesign --force --sign - wb32
