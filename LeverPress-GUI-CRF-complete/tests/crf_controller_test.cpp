#include <cassert>
#include <climits>
#include <iostream>
#include <string>
#include "../leverTaskControllerWindow/leverTaskControllerWindow.ino"

void resetCrf(unsigned long start=1000) {
 taskMode=IMMEDIATE;trialState=NO_TRIAL;activeLever=0;
 sessionActive=stopPending=valveActive=valveGapActive=primeActive=omissionPressEvents=false;
 primeRenewedAt=valveStartedAt=valveClosedAt=0;
 trialWindowMs=15000;trialPauseMs=1000;buzzerMs=500;buzzerHz=4000;
 trialNumber=trialStartedAt=trialGapStartedAt=0;
 trialLever1=trialLever2=trialActivePresses=0;continueRequested=false;
 windowConfigured=omissionConfigured=riConfigured=viConfigured=crfConfigured=false;
 omissionRewardLimit=omissionSessionDurationMs=omissionRewards=omissionSessionStartedAt=0;
 riHarvested=false;riArmOffsetMs=riHarvestOffsetMs=0;
 batchLogging=batchReadPending=false;batchReadTarget=0;batchPressCount=0;batchDropped=0;
 batchSnapshot={};batchDeferredError=nullptr;
 queueHead=queueTail=queueCount=0;pressNumber=0;commandLength=0;commandOverflow=false;
 lever1={2,3,1,INVALID,0,false};lever2={9,10,2,INVALID,0,false};
 mockNow=start;mockToneCount=mockToneHz=mockNoToneCount=0;mockToneMs=mockToneAt=0;
 std::fill(std::begin(mockPins),std::end(mockPins),LOW);
 std::fill(std::begin(mockRisingEdges),std::end(mockRisingEdges),0);
 mockPins[lever1.noPin]=mockPins[lever2.noPin]=HIGH;
 Serial.output.clear();Serial.input.clear();Serial.writeCalls=0;Serial.readingAllowed=true;
 mockAllowWrite=[](){return !batchCritical();};
}
std::string cmd(const std::string &value) {
 assert(value.size()<sizeof(commandBuffer));
 std::copy(value.begin(),value.end(),commandBuffer);commandLength=static_cast<byte>(value.size());
 auto before=Serial.output.size();handleCommand();commandLength=0;
 return Serial.output.substr(before);
}
void at(unsigned long time) {mockNow=time;loop();}
void press(byte id,unsigned long time) {mockNow=time;serviceTrial(time);handlePress(id,time);}
void configure(const char *active="LEVER2",unsigned long pause=1000,bool batch=true) {
 assert(cmd("SET_TASK,CRF")=="ACK_TASK,CRF\r\n");
 assert(cmd(std::string("SET_ACTIVE,")+active)==std::string("ACK_ACTIVE,")+active+"\r\n");
 auto values=std::to_string(pause)+",500,4000";
 assert(cmd("SET_CRF,"+values)=="ACK_CRF,"+values+"\r\n");
 if(batch)assert(cmd("SET_PRESS_LOG,BATCH")=="ACK_PRESS_LOG,BATCH,1024,250\r\n");
 assert(cmd("START")==std::string("ACK_START\r\n")+(batch?"":"CRF_START,1,1000\r\n"));
}
void ackAndContinue(unsigned long id) {
 auto number=std::to_string(id);
 assert(cmd("ACK_BATCH,"+number)=="ACK_BATCH,"+number+"\r\n");
 assert(cmd("CONTINUE")=="ACK_CONTINUE,"+number+"\r\n");
}
void testConfiguration() {
 resetCrf();static_assert(solenoidMs==250,"Preserve current calibration");
 assert(cmd("SET_TASK,CRF")=="ACK_TASK,CRF\r\n");
 assert(cmd("START")=="ERROR,CONFIGURE_CRF_BEFORE_START\r\n");
 for(auto bad:{"", "1000", "1000,500", "1000,500,4000,1", "-1,500,4000", "1,2,-3", "1.5,2,4000", "3600001,1,4000", "1,3600001,4000", "1,2,30", "1,2,20001", "999999999999999999999,1,4000"})
   assert(cmd(std::string("SET_CRF,")+bad)=="ERROR,INVALID_CRF_SETTINGS\r\n");
 assert(cmd("SET_CRF,0,0,31")=="ACK_CRF,0,0,31\r\n");
 assert(cmd("SET_CRF,3600000,3600000,20000")=="ACK_CRF,3600000,3600000,20000\r\n");
 cmd("SET_TASK,CRF");assert(!crfConfigured && cmd("START")=="ERROR,CONFIGURE_CRF_BEFORE_START\r\n");
 cmd("SET_CRF,1000,500,4000");cmd("SET_TRIAL,15000,1000,500,4000");
 assert(!crfConfigured && cmd("START")=="ERROR,CONFIGURE_CRF_BEFORE_START\r\n");
}
void testImmediateActivePressesAndMetadata() {
 for(auto selected:{"LEVER1","LEVER2","BOTH"}) {
   resetCrf();configure(selected);
   assert(mockToneCount==1 && mockToneAt==1000 && mockToneMs==500 && mockToneHz==4000);
   auto output=Serial.output;
   byte active=std::string(selected)=="LEVER1"?1:2;
   if(std::string(selected)!="BOTH") {
     press(active==1?2:1,1001);assert(!valveActive && trialState==TRIAL_RUNNING);
   }
   press(active,1002); // Reward during the cue: no arming/tone-offset delay.
   assert(valveActive && valveStartedAt==1002 && mockPins[solenoidPin]==HIGH);
   assert(trialState==WAIT_REWARD && trialActivePresses==1 && mockRisingEdges[solenoidPin]==1);
   assert(batchSnapshot.valid && batchSnapshot.water && batchSnapshot.completed);
   assert(batchSnapshot.startMs==1000 && batchSnapshot.endMs==1002);
   assert(batchSnapshot.windowStart==0 && batchSnapshot.windowEnd==0 && batchSnapshot.mode==CRF);
   assert(mockNoToneCount==0); // Immediate collection never truncates the programmed cue.
   assert(Serial.output==output); // Silent on harvesting and throughout pulse.
   cmd("GET_BATCH");at(1251);assert(valveActive && Serial.output==output);
   at(1252);assert(!valveActive && Serial.output.find("BATCH_READY,1,")!=std::string::npos);
   assert(cmd("GET_CONTEXT,1")==std::string("CONTEXT,1,CRF,")+selected+",250\r\n");
   assert(cmd("GET_WINDOW,1")=="WINDOW,1,0,0\r\n");
   auto stored=batchPressCount;press(active,1300);assert(batchPressCount==stored && mockRisingEdges[solenoidPin]==1);
 }
}
void testPauseAndAcknowledgment() {
 for(unsigned long pause:{0UL,1000UL,2000UL}) {
   resetCrf();configure("LEVER2",pause);press(2,1100);
   at(1350);assert(!valveActive && trialState==TRIAL_GAP);
   assert(cmd("CONTINUE")=="ERROR,DATA_PENDING\r\n");
   at(1350+pause+100);assert(trialNumber==1); // Never auto-rearm without saved-data ACK.
   assert(cmd("START")=="ERROR,DATA_PENDING\r\n");
   assert(cmd("SET_TASK,TRIAL")=="ERROR,STOP_BEFORE_CONFIGURING\r\n");
   ackAndContinue(1);at(mockNow+1);assert(trialNumber==2 && mockToneCount==2);
   auto started=trialStartedAt;press(2,started+1);at(started+1+solenoidMs);
   ackAndContinue(2);
   const auto closed=started+1+solenoidMs;
   if(pause>0){at(closed+pause-1);assert(trialNumber==2);}
   at(closed+pause);assert(trialNumber==3 && mockToneCount==3);
   assert(trialStartedAt==closed+pause);
 }
}
void testNoDeadlineAndLongCapturedTime() {
 resetCrf();configure();auto output=Serial.output;
 at(1000+3600001UL);assert(trialState==TRIAL_RUNNING && trialNumber==1 && !valveActive);
 assert(mockToneCount==1 && Serial.output==output);
 press(1,mockNow+10);assert(!valveActive && trialState==TRIAL_RUNNING);
 press(2,mockNow+10);assert(valveActive && batchSnapshot.completed && batchSnapshot.water);
 assert((batchPressWords[0]>>1)==3600011UL && (batchPressWords[1]>>1)==3600021UL);
 assert(batchSnapshot.endMs-batchSnapshot.startMs==3600021UL);
}
void testHeldLeverAndCooldownPress() {
 resetCrf();configure();at(1000);at(1010); // Arm contact-edge detectors after release.
 mockPins[lever2.noPin]=LOW;mockPins[lever2.ncPin]=HIGH;at(1020);at(1030);
 assert(valveActive && mockRisingEdges[solenoidPin]==1);
 at(1280);ackAndContinue(1);
 // Release then press while in cooldown. That press is ignored, and holding
 // it through the next buzzer cannot become a new rewarded edge.
 mockPins[lever2.noPin]=HIGH;mockPins[lever2.ncPin]=LOW;at(1300);at(1310);
 mockPins[lever2.noPin]=LOW;mockPins[lever2.ncPin]=HIGH;at(1400);at(1410);
 assert(batchPressCount==1 && mockRisingEdges[solenoidPin]==1);
 at(2280);at(2300);assert(trialNumber==2 && !valveActive && batchPressCount==0);
 mockPins[lever2.noPin]=HIGH;mockPins[lever2.ncPin]=LOW;at(2310);at(2320);
 mockPins[lever2.noPin]=LOW;mockPins[lever2.ncPin]=HIGH;at(2330);at(2340);
 assert(valveActive && mockRisingEdges[solenoidPin]==2 && batchPressCount==1);
}
void testStopRetainsDataAndClosesPulse() {
 resetCrf();configure();press(1,1200);
 assert(cmd("STOP")=="ACK_STOP\r\n");
 assert(batchSnapshot.valid && !batchSnapshot.completed && !batchSnapshot.water && batchPressCount==1);
 assert(cmd("GET_CONTEXT,1")=="CONTEXT,1,CRF,LEVER2,250\r\n");
 assert(cmd("SET_TASK,TRIAL")=="ERROR,DATA_PENDING\r\n");
 assert(cmd("START")=="ERROR,DATA_PENDING\r\n");
 assert(cmd("GET_PRESS,1,1")=="PRESS_DATA,1,1,400\r\n");
 assert(cmd("ACK_BATCH,1")=="ACK_BATCH,1\r\n");
 cmd("SET_TASK,TRIAL");assert(!crfConfigured);
 resetCrf();configure();press(2,1100);
 assert(cmd("STOP").empty() && stopPending && valveActive);
 at(1349);assert(stopPending && valveActive);
 at(1350);assert(!valveActive && !stopPending && Serial.output.find("ACK_STOP\r\n")!=std::string::npos);
 assert(batchSnapshot.completed && batchSnapshot.water && mockRisingEdges[solenoidPin]==1);
}
void testLegacyAndRollover() {
 resetCrf();configure("BOTH",1000,false);
 assert(cmd("SET_CRF,1,2,4000")=="ERROR,STOP_BEFORE_CONFIGURING\r\n");
 press(1,1000);
 assert(Serial.output.find("CRF_END,1,1,1,1,1,0,1,1000,1000\r\n")!=std::string::npos);
 resetCrf(ULONG_MAX-100);configure();
 const auto start=trialStartedAt;
 press(2,start+200);
 assert(valveActive && batchSnapshot.startMs==static_cast<uint32_t>(start));
 assert(batchSnapshot.endMs==static_cast<uint32_t>(start+200));
 assert((batchPressWords[0]>>1)==200);
 at(mockNow+solenoidMs);assert(!valveActive);
}
void testOverflowDoesNotReward() {
 resetCrf();configure();
 for(unsigned long n=0;n<1024;n++)press(1,1100+n);
 assert(batchPressCount==1024 && !valveActive);
 press(2,2200);assert(!sessionActive && !valveActive && batchDropped==1);
 assert(batchSnapshot.valid && !batchSnapshot.completed && !batchSnapshot.water && batchSnapshot.active==0);
 assert(mockRisingEdges[solenoidPin]==0);
}
void testHostRewardLimitCannotStartAnotherCycle() {
 resetCrf();configure();
 for(unsigned long cycle=1;cycle<=100;cycle++) {
   assert(trialNumber==cycle && trialState==TRIAL_RUNNING);
   press(2,mockNow+20);assert(valveActive && mockRisingEdges[solenoidPin]==cycle);
   at(mockNow+solenoidMs);assert(!valveActive);
   const auto number=std::to_string(cycle);
   assert(cmd("ACK_BATCH,"+number)=="ACK_BATCH,"+number+"\r\n");
   if(cycle<100) {
     assert(cmd("CONTINUE")=="ACK_CONTINUE,"+number+"\r\n");
     at(mockNow+1000);
   }
 }
 at(mockNow+3600000UL); // Host has counted100; no CONTINUE means no trial101.
 press(2,mockNow+20);
 assert(trialNumber==100 && mockToneCount==100 && mockRisingEdges[solenoidPin]==100);
 assert(cmd("STOP")=="ACK_STOP\r\n" && !sessionActive);
}
int main() {
 testConfiguration();testImmediateActivePressesAndMetadata();testPauseAndAcknowledgment();
 testNoDeadlineAndLongCapturedTime();testHeldLeverAndCooldownPress();
 testStopRetainsDataAndClosesPulse();testLegacyAndRollover();testOverflowDoesNotReward();
 testHostRewardLimitCannotStartAnotherCycle();
 std::cout<<"CRF immediate active-lever reward, cue, pulse/pause, holdoff, no deadline, BATCH, STOP and rollover checks passed.\n";
}
