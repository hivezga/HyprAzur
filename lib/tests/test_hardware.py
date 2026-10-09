"""lib/hardware.py: the settings each kind of machine gets (simulated hardware)."""

import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import hardware  # noqa: E402

ALL_ON = {"sessionEnv": True, "shaderCache": True, "browserVideo": True}


def gpu(slot, vendor, *, boot=False, integrated=False, driver=None, gsp=True):
    g = {"slot": slot, "vendor": vendor, "name": vendor + " gpu", "bootVga": boot, "integrated": integrated,
         "driver": driver or {"nvidia": "nvidia", "amd": "amdgpu", "intel": "i915"}[vendor]}
    if vendor == "nvidia":
        g.update(proprietary=g["driver"] == "nvidia", gsp=gsp)
    return g


def profile(gpus, display, offload="", hybrid=False):
    return {"gpus": gpus, "display": display, "offloadGpu": offload, "hybrid": hybrid,
            "cpu": {}, "laptop": hybrid, "memoryGiB": 16, "browsers": []}


class TestPlan(unittest.TestCase):
    def setUp(self):
        # Plans don't depend on which VA-API drivers this test machine has.
        self._va = hardware.va_present
        hardware.va_present = lambda driver: True

    def tearDown(self):
        hardware.va_present = self._va

    def test_nvidia_desktop(self):
        p = hardware.plan(profile([gpu("a", "nvidia", boot=True)], "a"), ALL_ON)
        self.assertEqual(p["env"]["LIBVA_DRIVER_NAME"], "nvidia")
        self.assertEqual(p["env"]["__GLX_VENDOR_LIBRARY_NAME"], "nvidia")
        self.assertEqual(p["env"]["NVD_BACKEND"], "direct")
        self.assertIn("__GL_SHADER_DISK_CACHE_SIZE", p["env"])
        self.assertNotIn("MESA_SHADER_CACHE_MAX_SIZE", p["env"])
        self.assertIsNone(p["offload"])

    def test_old_nvidia_uses_direct_backend_too(self):
        # nvidia-vaapi-driver's EGL backend is broken on driver 525+.
        p = hardware.plan(profile([gpu("a", "nvidia", boot=True, gsp=False)], "a"), ALL_ON)
        self.assertEqual(p["env"]["NVD_BACKEND"], "direct")

    def test_missing_vaapi_driver_sets_no_vaapi_env(self):
        hardware.va_present = lambda driver: False
        p = hardware.plan(profile([gpu("a", "nvidia", boot=True)], "a"), ALL_ON)
        self.assertNotIn("LIBVA_DRIVER_NAME", p["env"])
        self.assertNotIn("NVD_BACKEND", p["env"])
        self.assertEqual(p["browserFeatures"], [])
        self.assertTrue(any("libva-nvidia-driver" in w for w in p["warnings"]))

    def test_nouveau_gets_nothing_nvidia_specific(self):
        p = hardware.plan(profile([gpu("a", "nvidia", boot=True, driver="nouveau")], "a"), ALL_ON)
        self.assertNotIn("LIBVA_DRIVER_NAME", p["env"])
        self.assertNotIn("__GL_SHADER_DISK_CACHE_SIZE", p["env"])
        self.assertEqual(p["browserFeatures"], [])

    def test_amd_desktop(self):
        p = hardware.plan(profile([gpu("a", "amd", boot=True)], "a"), ALL_ON)
        self.assertEqual(p["env"]["LIBVA_DRIVER_NAME"], "radeonsi")
        self.assertEqual(p["env"]["MESA_SHADER_CACHE_MAX_SIZE"], "12G")
        self.assertNotIn("__GLX_VENDOR_LIBRARY_NAME", p["env"])
        self.assertEqual(p["browserFeatures"], [])

    def test_hybrid_laptop_keeps_nvidia_off_the_display_path(self):
        # Intel drives the panel; forcing NVIDIA's VA-API/GLX there breaks video in browsers.
        gs = [gpu("i", "intel", boot=True, integrated=True), gpu("n", "nvidia")]
        p = hardware.plan(profile(gs, "i", offload="n", hybrid=True), ALL_ON)
        self.assertNotEqual(p["env"].get("LIBVA_DRIVER_NAME"), "nvidia")
        self.assertNotIn("__GLX_VENDOR_LIBRARY_NAME", p["env"])
        self.assertEqual(p["env"]["NVD_BACKEND"], "direct")
        self.assertIn("__GL_SHADER_DISK_CACHE_SIZE", p["env"])
        self.assertIn("MESA_SHADER_CACHE_MAX_SIZE", p["env"])
        self.assertEqual(p["browserFeatures"], [])
        self.assertEqual(p["offload"]["command"], "prime-run")

    def test_amd_hybrid_offloads_with_dri_prime(self):
        gs = [gpu("i", "amd", boot=True, integrated=True), gpu("d", "amd")]
        p = hardware.plan(profile(gs, "i", offload="d", hybrid=True), ALL_ON)
        self.assertEqual(p["offload"]["command"], "env DRI_PRIME=1")

    def test_switches_turn_things_off(self):
        p = hardware.plan(profile([gpu("a", "nvidia", boot=True)], "a"),
                          {"sessionEnv": False, "shaderCache": False, "browserVideo": False})
        self.assertEqual(p["env"], {})
        self.assertEqual(p["browserFeatures"], [])


class TestFlagsFile(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.file = Path(self.dir.name) / "brave-flags.conf"

    def tearDown(self):
        self.dir.cleanup()

    def test_block_added_and_removed(self):
        changed, _ = hardware.flags_block(self.file, ["VaapiOnNvidiaGPUs"])
        self.assertTrue(changed)
        self.assertIn("--enable-features=VaapiOnNvidiaGPUs", self.file.read_text())
        self.assertFalse(hardware.flags_block(self.file, ["VaapiOnNvidiaGPUs"])[0])     # idempotent
        hardware.flags_block(self.file, [])
        self.assertFalse(self.file.exists())                                            # nothing left: file gone

    def test_your_flags_are_kept_and_merged(self):
        self.file.write_text("--ozone-platform=wayland\n--enable-features=TouchpadOverscrollHistoryNavigation\n")
        hardware.flags_block(self.file, ["VaapiOnNvidiaGPUs"])
        text = self.file.read_text()
        self.assertTrue(text.startswith("--ozone-platform=wayland\n--enable-features=TouchpadOverscrollHistoryNavigation\n"))
        # Chromium uses the last --enable-features line: ours carries both.
        self.assertTrue(text.rstrip().splitlines()[-2].endswith("TouchpadOverscrollHistoryNavigation,VaapiOnNvidiaGPUs"))
        hardware.flags_block(self.file, [])
        self.assertEqual(self.file.read_text(), "--ozone-platform=wayland\n--enable-features=TouchpadOverscrollHistoryNavigation\n")


if __name__ == "__main__":
    unittest.main()
