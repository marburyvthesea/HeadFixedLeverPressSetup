"""Serial excerpts based on the current GUI's MockBufferedController and MockLiveController."""
import unittest

from protocol import Session


class ProtocolTests(unittest.TestCase):
    def setUp(self):
        self.session = Session()

    def feed(self, *records, at="18-Dec-2026 10:00:00"):
        for record in records:
            self.session.feed(f"{at}\t{record}")
        return self.session.snapshot()

    def start(self, mode):
        self.feed("ACK_STOP", "BATCH_EMPTY", f"ACK_TASK,{mode}", "ACK_ACTIVE,LEVER2",
                  "E (254792) TUSB:BCD: Unknown Condition", "ACK_START")

    def test_recovered_trial_is_from_a_previous_session(self):
        result = self.feed("ACK_STOP", "BATCH_READY,9,2,0,1,1,0", "COUNTS,9,1,1,1",
                           "CONTEXT,9,RI,LEVER2,250", "PRESS_DATA,9,1,0,201", "ACK_BATCH,9")
        self.assertEqual(result["state"], "setup")
        self.assertEqual(result["history"], [])
        result = self.feed("ACK_TASK,CRF", "ACK_ACTIVE,BOTH", "ACK_START")
        self.assertEqual((result["mode"], result["active"], result["state"]), ("CRF", "BOTH", "started"))
        self.assertEqual((result["presses"], result["rewards"]), ([0, 0], 0))

    def test_batch_commits_once_and_only_on_ack(self):
        for mode, window in [("TRIAL", "0,1000"), ("WINDOW", "50,500"),
                             ("RI", "50,1000"), ("CRF", "0,0")]:
            with self.subTest(mode=mode):
                self.session = Session()
                self.start(mode)
                end = 1100 if mode in ("RI", "CRF") else 2000
                result = self.feed("BATCH_READY,1,2,0,1,1,0", f"META,1,1000,{end}",
                                   "COUNTS,1,1,1,1", f"WINDOW,1,{window}",
                                   f"CONTEXT,1,{mode},LEVER2,250", "PRESS_DATA,1,1,0,201")
                self.assertEqual((result["presses"], result["rewards"]), ([0, 0], 0))
                result = self.feed("ACK_BATCH,1", "ACK_BATCH,1", "ACK_CONTINUE,1")
                self.assertEqual((result["presses"], result["rewards"]), ([1, 1], 1))
                self.assertEqual(result["qualifying"], 1)
                self.assertEqual((result["completed"], result["current"]), (1, 2))
                self.assertEqual(result["history"], [{"index": 1, "l1": 1, "l2": 1, "rewards": 1}])

    def test_stop_can_precede_final_aborted_batch(self):
        self.start("CRF")
        result = self.feed("ACK_STOP", "BATCH_READY,1,1,0,0,0,0", "COUNTS,1,1,0,0",
                           "PRESS_DATA,1,1,0", "ACK_BATCH,1")
        self.assertEqual((result["state"], result["aborted"], result["completed"]), ("stopped", 1, 0))
        self.assertEqual((result["presses"], result["rewards"]), ([1, 0], 0))

    def test_overflow_does_not_add_dropped_timestamps_again(self):
        self.start("TRIAL")
        result = self.feed("BATCH_READY,1,1024,1,0,0,0", "COUNTS,1,603,422,422", "ACK_BATCH,1")
        self.assertEqual((result["presses"], result["aborted"], result["dropped"]), ([603, 422], 1, 1))
        self.assertEqual(result["qualifying"], 422)

    def test_mismatched_batch_cannot_credit_a_reward(self):
        self.start("WINDOW")
        result = self.feed("BATCH_READY,1,2,0,1,1,0", "COUNTS,2,1,1,1", "ACK_BATCH,1")
        self.assertEqual((result["presses"], result["rewards"]), ([0, 0], 0))
        self.assertTrue(result["warnings"])

    def test_qualifying_only_counts_selected_presses_inside_the_window(self):
        self.start("WINDOW")
        result = self.feed("BATCH_READY,1,5,0,1,1,0", "COUNTS,1,1,4,2", "ACK_BATCH,1",
                           "ACK_CONTINUE,1", "BATCH_READY,2,2,0,1,1,0", "COUNTS,2,0,2,1", "ACK_BATCH,2")
        self.assertEqual((result["presses"], result["qualifying"], result["rewards"]), ([1, 6], 3, 2))

    def test_immediate_timestamps_and_history_bounds(self):
        self.start("IMMEDIATE")
        self.feed("PRESS,1,1,0,900", *(f"PRESS,{n},2,1,{n * 500}" for n in range(2, 64)))
        end = "18-Dec-2026 10:00:32"
        result = self.feed("ACK_STOP", at=end)
        self.assertEqual(result["started_at"], "18-Dec-2026 10:00:00")
        self.assertEqual((result["ended_at"], result["last_at"]), (end, end))
        self.assertEqual((result["presses"], result["completed"], result["rewards"]), ([1, 62], 63, 62))
        self.assertEqual([row["index"] for row in result["history"]], list(range(4, 64)))
        self.assertLessEqual(len(result["recent"]), 20)
        self.assertEqual(result["recent"][0]["time"], end)
        self.assertEqual(result["warnings"], [])

    def test_only_acknowledged_limits_are_reported(self):
        result = self.feed("ACK_TASK,OMISSION", "ACK_OMISSION_LIMITS,100,2400000", "ACK_START")
        self.assertEqual((result["reward_limit"], result["duration_ms"]), (100, 2400000))

    def test_omission_legacy_reset_is_not_a_second_press(self):
        self.start("OMISSION")
        result = self.feed("INTERVAL_START,1,1000", "OMISSION_PRESS,1,1,1100", "OMISSION_PRESS,1,2,1200",
                           "LEVER_PRESS,1,2,1200", "INTERVAL_RESET,1", "INTERVAL_END,1,RESET,2",
                           "INTERVAL_START,2,2000", "OMISSION_PRESS,2,1,2100", "REWARD,2",
                           "INTERVAL_END,2,REWARD,1", "OMISSION_STOP,REWARD_LIMIT", "ACK_STOP")
        self.assertEqual((result["presses"], result["completed"], result["rewards"]), ([2, 1], 2, 1))
        self.assertEqual(result["resets"], 1)
        self.assertEqual([row["rewards"] for row in result["history"]], [0, 1])

    def test_vi_reward_lands_in_its_original_cycle(self):
        self.start("VI")
        before = self.feed("VI_CYCLE,1,1000,1844", "VI_PRESS,1,1,UNSELECTED,1,2844",
                           "VI_PRESS,2,2,REWARD,1,2849", "VI_CYCLE,2,3000,1828")
        self.assertEqual(before["rewards"], 0)
        result = self.feed("VI_REWARD,1,2,1,2849,3149", "VI_PRESS,3,2,REWARD,2,4900",
                           "VI_REWARD_CANCELLED,3,2,4900", "VI_END,2,4990,3,2,1,1", "ACK_STOP")
        self.assertEqual((result["presses"], result["rewards"]), ([1, 2], 1))
        self.assertEqual((result["earned"], result["cancelled"]), (2, 1))
        self.assertEqual((result["completed"], result["aborted"]), (1, 1))
        self.assertEqual([row["rewards"] for row in result["history"]], [1, 0])
        self.assertEqual([row["rewards"] for row in before["history"]], [0, 0])
        self.assertEqual(before["presses"], [1, 1])
        self.assertEqual(result["warnings"], [])

    def test_malformed_records_are_not_counted(self):
        self.start("IMMEDIATE")
        result = self.feed("PRESS,1", "PRESS,a,1,1,20", "PRESS,1,9,1,40", "PRESS,1,2,1,52")
        self.assertEqual((result["presses"], result["rewards"]), ([0, 1], 1))
        self.assertTrue(result["warnings"])

    def test_controller_error_survives_stop_acknowledgment(self):
        self.start("RI")
        result = self.feed("ERROR,INJECTED_READOUT_FAILURE", "ACK_STOP")
        self.assertEqual(result["state"], "error")
        self.assertTrue(result["error"])
