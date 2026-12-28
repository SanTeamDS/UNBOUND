import copy, unittest
from analyze import analyze,pct,verified_comparison

def row(mode="stock", i=0):
    return dict(schema=1,id=str(i),mode=mode,count=3,warm_s=10.0,os="SYNTHETIC",device_model="fixture",engine="fixture",physics_engine="Jolt Physics",headless=False,renderer="fixture",display="fixture",viewport="x",vsync=1,frames=4,wall_s=.1,physics_ticks=6,physics_hz=60,wall_ms=[10,20,30,40],viewport_gpu_ms=[],viewport_render_cpu_ms=[],sampled_engine_physics_ms=[1],wall_over_33_333ms=1,asleep_at_end=0,diagnostic_counters_ray_count_ray_wall_us_substeps_probes=None)
class Test(unittest.TestCase):
    def test_interpolation(self):
        self.assertEqual(pct([4,1,3,2],.5),2.5)
        self.assertEqual(pct([],0.5),None)
    def test_headless(self):
        r=row();r["headless"]=True
        self.assertIsNone(analyze(r)["mean_application_frames_per_s"]);self.assertIsNone(analyze(r)["viewport_gpu_ms"])
    def test_counts_only_diagnostic(self):
        r=row();r["diagnostic_counters_ray_count_ray_wall_us_substeps_probes"]=[4,6,8,2]
        self.assertEqual(analyze(r)["timed_ray_wrapper_us_per_call"],1.5)
        self.assertTrue(analyze(r)["diagnostic_only"])
    def test_short_window(self):
        r=row();r["wall_s"]=60
        with self.assertRaises(ValueError): analyze(r)
    def test_unavailable_gpu(self):
        self.assertEqual(analyze(row())["viewport_gpu_ms"]["n"],0)
        self.assertIsNone(analyze(row())["viewport_gpu_ms"]["p99"])
    def test_valid_blocks(self):
        rr=[row(m,i) for i,m in enumerate(["stock","sleep","sleep","stock","sleep","stock","stock","sleep"])]
        self.assertEqual(verified_comparison(rr)["conditional_deltas"][0]["median_delta_ms"],0)
        for key,val in (("vsync",4),("count",25),("wall_s",.16),("headless",True),("diagnostic_counters_ray_count_ray_wall_us_substeps_probes",[1]*4),("id","2"),("mode","stock")):
            q=copy.deepcopy(rr);q[1][key]=val
            with self.subTest(key=key):
                with self.assertRaises(ValueError):verified_comparison(q)
    def test_nan_refused(self):
        r=row();r["viewport_gpu_ms"]=[float("nan")]
        with self.assertRaises(ValueError):analyze(r)
if __name__=="__main__": unittest.main()
