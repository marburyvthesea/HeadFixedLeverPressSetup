// Host checks for the VI (variable-interval) task of the unified sketch.
// The actual .ino is compiled against the mock Arduino.h; no board is needed.
//   g++ -std=c++17 -Wall -Wextra -Werror -I tests tests/vi_controller_test.cpp -o /tmp/vi_controller_test
#include <cassert>
#include <climits>
#include <cmath>
#include <iostream>
#include <random>
#include <sstream>
#include <string>
#include <vector>
#include "../leverTaskControllerWindow/leverTaskControllerWindow.ino"

void resetVi(unsigned long start=1000) {
 taskMode=IMMEDIATE;trialState=NO_TRIAL;activeLever=0;
 sessionActive=stopPending=valveActive=valveGapActive=primeActive=omissionPressEvents=false;
 primeRenewedAt=valveStartedAt=valveClosedAt=0;
 trialNumber=trialStartedAt=trialGapStartedAt=0;continueRequested=false;
 windowConfigured=omissionConfigured=viConfigured=false;
 batchLogging=batchReadPending=false;batchReadTarget=0;batchPressCount=0;batchDropped=0;
 batchSnapshot={};batchDeferredError=nullptr;
 queueHead=queueTail=queueCount=0;pressNumber=0;commandLength=0;commandOverflow=false;
 viCycle=viCycleStartedAt=viAvailableOffsetMs=0;viRewardTaken=viTimeoutActive=false;
 viPressCount=viRewardsEarned=viValveOpens=0;viPendingHead=viPendingCount=0;
 lever1={2,3,1,INVALID,0,false};lever2={9,10,2,INVALID,0,false};
 mockNow=start;mockToneCount=0;mockToneHz=0;mockToneMs=0;mockToneAt=0;
 std::fill(std::begin(mockPins),std::end(mockPins),LOW);
 std::fill(std::begin(mockRisingEdges),std::end(mockRisingEdges),0);
 mockPins[lever1.noPin]=mockPins[lever2.noPin]=HIGH; // both released
 Serial.output.clear();Serial.input.clear();Serial.writeCalls=0;Serial.readingAllowed=true;
 mockAllowWrite=nullptr;
}
std::string cmd(const std::string &value) {
 assert(value.size()<sizeof(commandBuffer));
 std::copy(value.begin(),value.end(),commandBuffer);commandLength=static_cast<byte>(value.size());
 auto before=Serial.output.size();handleCommand();commandLength=0;
 return Serial.output.substr(before);
}
// Run loop() once per millisecond up to and including `time`; return new output.
std::string runTo(unsigned long time) {
 auto before=Serial.output.size();
 assert(time-mockNow<86400000UL); // forward only (wrap-safe)
 while(mockNow!=time){mockNow++;loop();}
 return Serial.output.substr(before);
}
std::string pressAt(byte id,unsigned long time) {
 if(time!=mockNow)runTo(time-1);
 mockNow=time;
 auto before=Serial.output.size();
 serviceTrial(mockNow);handlePress(id,mockNow);
 return Serial.output.substr(before);
}
std::vector<std::string> split(const std::string &line) {
 std::vector<std::string> out;std::istringstream in(line);std::string field;
 while(std::getline(in,field,','))out.push_back(field);
 return out;
}
std::vector<std::vector<std::string>> records(const std::string &text,const std::string &kind) {
 std::vector<std::vector<std::string>> out;std::istringstream in(text);std::string line;
 while(std::getline(in,line)){
  if(!line.empty() && line.back()=='\r')line.pop_back();
  auto f=split(line);if(!f.empty() && f[0]==kind)out.push_back(f);
 }
 return out;
}
// Independent copy of the generator in the sketch, to predict the schedule.
struct RefRng {
 uint32_t state;
 unsigned long draw(unsigned long low,unsigned long high){
  uint32_t span=(uint32_t)(high-low+1UL),limit=UINT32_MAX-(UINT32_MAX%span),value;
  do{state^=state<<13;state^=state>>17;state^=state<<5;value=state-1U;}while(value>=limit);
  return low+value%span;
 }
};
std::string start(const std::string &settings,const char *active="LEVER2") {
 assert(cmd("SET_TASK,VI")=="ACK_TASK,VI\r\n");
 assert(cmd(std::string("SET_ACTIVE,")+active)==std::string("ACK_ACTIVE,")+active+"\r\n");
 assert(cmd("SET_VI,"+settings)=="ACK_VI,"+settings+"\r\n");
 return cmd("START");
}

void testConfiguration() {
 resetVi();
 assert(cmd("SET_TASK,VI")=="ACK_TASK,VI\r\n");
 assert(cmd("START")=="ERROR,CONFIGURE_VI_BEFORE_START\r\n" && !sessionActive);
 for(auto bad:{"SET_VI,999,0,8000,0,0,1","SET_VI,3600001,0,8000,0,0,1",
   "SET_VI,30000,30001,8000,0,0,1","SET_VI,30000,1000,30,1000,0,1",
   "SET_VI,30000,1000,20001,1000,0,1","SET_VI,30000,1000,8000,30001,0,1",
   "SET_VI,30000,1000,8000,1000,3600001,1","SET_VI,30000,1000,8000,1000,0,0",
   "SET_VI,30000,1000,8000,1000,0","SET_VI,30000,1000,8000,1000,0,1,2",
   "SET_VI,30000,1000,8000,1000,0,2147483647","SET_VI,,1000,8000,1000,0,1",
   "SET_VI,30000,1000,8000,1000,0,1x"}) {
  assert(cmd(bad)=="ERROR,INVALID_VI_SETTINGS\r\n" && !viConfigured);
 }
 assert(cmd("SET_VI,30000,1000,8000,1000,0,7")=="ACK_VI,30000,1000,8000,1000,0,7\r\n");
 assert(viConfigured && viIntervalMs==30000 && viToneMs==1000 && viToneHz==8000);
 assert(viRewardDelayMs==1000 && viTimeoutMs==0 && viSeed==7);
 assert(cmd("SET_PRESS_LOG,BATCH")=="ERROR,BATCH_REQUIRES_TRIAL\r\n");
 assert(cmd("SET_PRESS_LOG,EVENTS")=="ERROR,EVENTS_REQUIRES_OMISSION\r\n");
 assert(cmd("SET_PRESS_LOG,OFF")=="ACK_PRESS_LOG,OFF\r\n");
 RefRng rng{7};unsigned long offset=rng.draw(0,29999);
 assert(cmd("START")=="ACK_START\r\nVI_CYCLE,1,1000,"+std::to_string(offset)+"\r\n");
 assert(sessionActive && trialState==NO_TRIAL && mockToneCount==0);
 assert(cmd("SET_VI,30000,1000,8000,1000,0,7")=="ERROR,STOP_BEFORE_CONFIGURING\r\n");
 assert(cmd("CONTINUE")=="ERROR,CONTINUE_NOT_EXPECTED\r\n");
 assert(cmd("GET_LEVERS")=="ERROR,HARDWARE_BUSY\r\n");
 assert(cmd("SET_PRIME,ON")=="ERROR,HARDWARE_BUSY\r\n" && !primeActive);
 assert(cmd("STOP")=="VI_END,1,1000,0,0,0,0\r\nACK_STOP\r\n" && !sessionActive);
 assert(cmd("STOP")=="ACK_STOP\r\n"); // No second summary for an idle controller.
 // Reconfiguring another task leaves the stored VI settings untouched.
 assert(cmd("SET_TASK,IMMEDIATE")=="ACK_TASK,IMMEDIATE\r\n" && viConfigured);
}

void testScheduleAndClassification() {
 resetVi();
 const unsigned long T=30000;RefRng rng{12345};
 assert(start("30000,1000,8000,1000,0,12345")=="ACK_START\r\nVI_CYCLE,1,1000,"+
   std::to_string(rng.draw(0,T-1))+"\r\n");
 unsigned long offset=viAvailableOffsetMs;assert(offset>=2 && offset<T-2000);
 unsigned long c1=1000;
 // Unselected lever: reported, never rewarded, does not consume the reward.
 assert(pressAt(1,c1+offset+1-1)=="VI_PRESS,1,1,UNSELECTED,1,"+std::to_string(c1+offset)+"\r\n");
 assert(!viRewardTaken && mockToneCount==0 && viPendingCount==0);
 resetVi();rng.state=12345;start("30000,1000,8000,1000,0,12345");rng.draw(0,T-1);
 // One millisecond before availability is EARLY; the offset itself is rewarded.
 assert(pressAt(2,c1+offset-1)=="VI_PRESS,1,2,EARLY,1,"+std::to_string(c1+offset-1)+"\r\n");
 assert(mockToneCount==0 && !valveActive && viPendingCount==0);
 unsigned long rewardMs=c1+offset;
 assert(pressAt(2,rewardMs)=="VI_PRESS,2,2,REWARD,1,"+std::to_string(rewardMs)+"\r\n");
 // Tone starts with the press; the valve stays closed for the reward delay.
 assert(mockToneCount==1 && mockToneHz==8000 && mockToneMs==1000 && mockToneAt==rewardMs);
 assert(!valveActive && mockPins[solenoidPin]==LOW && viPendingCount==1);
 assert(pressAt(2,rewardMs+20)=="VI_PRESS,3,2,LATE,1,"+std::to_string(rewardMs+20)+"\r\n");
 assert(runTo(rewardMs+999).empty() && !valveActive && mockRisingEdges[solenoidPin]==0);
 assert(runTo(rewardMs+1000)=="VI_REWARD,1,2,1,"+std::to_string(rewardMs)+","+
   std::to_string(rewardMs+1000)+"\r\n");
 assert(valveActive && mockPins[solenoidPin]==HIGH && mockRisingEdges[solenoidPin]==1);
 runTo(rewardMs+1000+solenoidMs-1);assert(valveActive);
 runTo(rewardMs+1000+solenoidMs);assert(!valveActive && mockPins[solenoidPin]==LOW);
 // The rest of the cycle is unrewarded however often the lever is pressed.
 assert(pressAt(2,c1+T-1)=="VI_PRESS,4,2,LATE,1,"+std::to_string(c1+T-1)+"\r\n");
 // Cycles run back to back: the next one starts exactly at T with a new draw.
 unsigned long next=rng.draw(0,T-1);
 assert(runTo(c1+T)=="VI_CYCLE,2,"+std::to_string(c1+T)+","+std::to_string(next)+"\r\n");
 // A reward that is not collected is lost when its cycle ends.
 unsigned long third=rng.draw(0,T-1);
 assert(runTo(c1+2*T)=="VI_CYCLE,3,"+std::to_string(c1+2*T)+","+std::to_string(third)+"\r\n");
 assert(viRewardsEarned==1 && viValveOpens==1 && mockToneCount==1 && mockRisingEdges[solenoidPin]==1);
 if(third>0)assert(pressAt(2,c1+2*T)=="VI_PRESS,5,2,EARLY,3,"+std::to_string(c1+2*T)+"\r\n");
 assert(cmd("STOP").rfind("VI_END,3,",0)==0);
}

void testBoundaryPressRollsCycleFirst() {
 // A press detected in the millisecond a cycle ends belongs to the NEW cycle.
 resetVi();start("1000,0,8000,0,0,99");
 unsigned long end=1000+1000;mockNow=end;
 auto out=Serial.output.size();handlePress(2,end);
 auto text=Serial.output.substr(out);
 assert(text.rfind("VI_CYCLE,2,2000,",0)==0 && viCycle==2);
 assert(records(text,"VI_PRESS").size()==1 && records(text,"VI_PRESS")[0][4]=="2");
}

void testToneOffAndImmediateReward() {
 resetVi();start("5000,0,8000,0,0,3","BOTH");
 unsigned long at=1000+viAvailableOffsetMs;
 auto text=pressAt(1,at); // BOTH: either lever collects from the single schedule.
 assert(text=="VI_PRESS,1,1,REWARD,1,"+std::to_string(at)+"\r\n");
 assert(mockToneCount==0);
 // Zero delay: the valve opens on the next service pass in the same millisecond.
 auto out=Serial.output.size();loop();
 assert(Serial.output.substr(out)=="VI_REWARD,1,1,1,"+std::to_string(at)+","+std::to_string(at)+"\r\n");
 assert(valveActive);
 if(at+1<1000+5000)assert(pressAt(2,at+1)=="VI_PRESS,2,2,LATE,1,"+std::to_string(at+1)+"\r\n");
}

void testConsecutiveRewardsDoNotOverlap() {
 // Reward at the end of one cycle and the start of the next: two full pulses.
 resetVi();start("2000,500,8000,300,0,5");
 viAvailableOffsetMs=1990;                       // force late availability
 unsigned long first=1000+1995;
 assert(pressAt(2,first).find(",REWARD,1,")!=std::string::npos);
 runTo(1000+2000);assert(viCycle==2);viAvailableOffsetMs=0; // force early availability
 unsigned long second=1000+2010;
 assert(pressAt(2,second).find(",REWARD,2,")!=std::string::npos);
 assert(viPendingCount==2 && mockToneCount==2);
 auto text=runTo(first+300+solenoidMs+valveClosedGapMs+400);
 auto rewards=records(text,"VI_REWARD");assert(rewards.size()==2);
 unsigned long open1=std::stoul(rewards[0][5]),open2=std::stoul(rewards[1][5]);
 assert(open1==first+300);
 assert(open2==open1+solenoidMs+valveClosedGapMs && open2>=second+300);
 assert(mockRisingEdges[solenoidPin]==2 && viValveOpens==2 && viPendingCount==0);
}

void testTimeout() {
 resetVi();start("10000,1000,8000,1000,4000,11");
 viAvailableOffsetMs=9000;unsigned long first=1000+9500;
 assert(pressAt(2,first).find(",REWARD,1,")!=std::string::npos);
 runTo(1000+10000);assert(viCycle==2);viAvailableOffsetMs=0;
 // Available again at once, but the lever is locked for timeoutMs after the press.
 assert(pressAt(2,first+2000).find(",TIMEOUT,2,")!=std::string::npos);
 assert(pressAt(1,first+2100).find(",UNSELECTED,2,")!=std::string::npos);
 assert(pressAt(2,first+4000).find(",TIMEOUT,2,")!=std::string::npos);
 assert(viRewardsEarned==1 && !viRewardTaken);
 // The availability clock kept running: the held reward is collected afterwards.
 assert(pressAt(2,first+4001).find(",REWARD,2,")!=std::string::npos);
 assert(viRewardsEarned==2);
}

void testStopCancelsPendingReward() {
 resetVi();start("5000,1000,8000,1000,0,21");
 unsigned long at=1000+viAvailableOffsetMs;pressAt(2,at);runTo(at+400);
 assert(viPendingCount==1 && !valveActive);
 assert(cmd("STOP")=="VI_REWARD_CANCELLED,1,1,"+std::to_string(at)+"\r\nVI_END,1,"+
   std::to_string(at+400)+",1,1,0,1\r\nACK_STOP\r\n");
 runTo(at+3000);assert(mockRisingEdges[solenoidPin]==0 && !valveActive && viPendingCount==0);
 // After STOP nothing is reported or rewarded.
 auto size=Serial.output.size();handlePress(2,mockNow);assert(Serial.output.size()==size);
 // STOP during an open pulse: the pulse finishes, then ACK_STOP.
 resetVi();start("5000,0,8000,0,0,21");
 at=1000+viAvailableOffsetMs;pressAt(2,at);loop();assert(valveActive);
 assert(cmd("STOP")=="VI_END,1,"+std::to_string(at)+",1,1,1,0\r\n");
 assert(stopPending && valveActive && mockPins[solenoidPin]==HIGH);
 assert(runTo(at+solenoidMs-1).empty() && valveActive);
 assert(runTo(at+solenoidMs)=="ACK_STOP\r\n" && !valveActive && mockPins[solenoidPin]==LOW);
 // A new session restarts the numbering and replays the same seeded schedule.
 unsigned long firstOffset=viAvailableOffsetMs;
 auto again=cmd("START");
 assert(again=="ACK_START\r\nVI_CYCLE,1,"+std::to_string(mockNow)+","+std::to_string(firstOffset)+"\r\n");
 assert(viPressCount==0 && viRewardsEarned==0 && viValveOpens==0);
}

void testClockWrap() {
 resetVi(ULONG_MAX-2500);start("5000,1000,8000,1000,3000,8");
 unsigned long c1=mockNow;viAvailableOffsetMs=2000;
 assert(pressAt(2,c1+1999).find(",EARLY,1,")!=std::string::npos);
 unsigned long at=c1+2400;                     // before the wrap
 assert(pressAt(2,at).find(",REWARD,1,")!=std::string::npos);
 auto text=runTo(at+1000);                     // valve opens after the wrap
 auto reward=records(text,"VI_REWARD");assert(reward.size()==1);
 assert(std::stoul(reward[0][5])==(unsigned long)(at+1000) && at+1000<at);
 assert(pressAt(2,at+2999).find(",TIMEOUT,2,")!=std::string::npos); // timeout spans the wrap
 assert(viCycle==2 && viCycleStartedAt==(unsigned long)(c1+5000));
}

// Reference: the availability-window rule of Otis-lab REACHER (Trigger.h /
// operant_VI): windowStart = cycleStart + random(0,T), windowEnd = cycleStart + T,
// first reinforced-lever press with windowStart <= t < windowEnd fires once.
struct ReferenceVi {
 uint32_t windowStart=0,windowEnd=0,interval=0;bool fired=false;
 bool press(uint32_t t){
  if(!fired && (int32_t)(t-windowStart)>=0 && (int32_t)(windowEnd-t)>0){fired=true;return true;}
  return false;
 }
};
void testPoissonSessionMatchesReference(unsigned long T,double ratePerSec,unsigned seed) {
 // One hour of lever activity through the real pin/debounce path, 1 ms steps.
 resetVi();
 start(std::to_string(T)+",1000,8000,1000,0,"+std::to_string(seed));
 std::mt19937 gen(seed);std::exponential_distribution<double> gap(ratePerSec/1000.0);
 const unsigned long sessionMs=3600000UL,holdMs=40,minGapMs=40;
 unsigned long nextDown=mockNow+minGapMs+(unsigned long)gap(gen),up=0;bool down=false;
 while(mockNow<1000+sessionMs){
  mockNow++;
  if(!down && mockNow>=nextDown){down=true;up=mockNow+holdMs;
   mockPins[lever2.noPin]=LOW;mockPins[lever2.ncPin]=HIGH;}
  else if(down && mockNow>=up){down=false;nextDown=mockNow+minGapMs+(unsigned long)gap(gen);
   mockPins[lever2.noPin]=HIGH;mockPins[lever2.ncPin]=LOW;}
  loop();
 }
 auto stop=cmd("STOP");runTo(mockNow+1000);
 auto cycles=records(Serial.output,"VI_CYCLE"),presses=records(Serial.output,"VI_PRESS");
 auto rewards=records(Serial.output,"VI_REWARD"),end=records(Serial.output,"VI_END");
 assert(Serial.output.find("ERROR")==std::string::npos && end.size()==1);
 assert(cycles.size()==sessionMs/T+1);
 // Offsets are within range and the cycles tile the session with no gaps.
 double meanOffset=0;
 for(size_t k=0;k<cycles.size();k++){
  assert(std::stoul(cycles[k][1])==k+1 && std::stoul(cycles[k][2])==1000+k*T);
  assert(std::stoul(cycles[k][3])<T);meanOffset+=std::stod(cycles[k][3])/cycles.size();
 }
 // Replay the same press times and the same offsets through the reference rule.
 ReferenceVi reference;size_t cycleIndex=0,rewarded=0,boundary=0;
 auto loadCycle=[&](size_t k){
  reference.windowStart=(uint32_t)(std::stoul(cycles[k][2])+std::stoul(cycles[k][3]));
  reference.windowEnd=(uint32_t)(std::stoul(cycles[k][2])+T);reference.fired=false;};
 loadCycle(0);
 for(auto &p:presses){
  unsigned long t=std::stoul(p[5]);
  while(cycleIndex+1<cycles.size() && t>=std::stoul(cycles[cycleIndex+1][2]))loadCycle(++cycleIndex);
  assert(std::stoul(p[4])==cycleIndex+1);
  bool expected=reference.press((uint32_t)t),actual=p[3]=="REWARD";
  if(t==std::stoul(cycles[cycleIndex][2]))boundary++;
  assert(expected==actual);rewarded+=actual;
  if(!actual)assert(p[3]==(t<reference.windowStart?"EARLY":"LATE"));
 }
 assert(rewarded<=cycles.size() && std::stoul(end[0][4])==rewarded);
 assert(std::stoul(end[0][3])==presses.size());
 assert(rewards.size()+std::stoul(end[0][6])==rewarded && mockRisingEdges[solenoidPin]==rewards.size());
 for(auto &r:rewards){
  unsigned long pressMs=std::stoul(r[4]),open=std::stoul(r[5]);
  assert(open>=pressMs+1000 && open<=pressMs+1000+solenoidMs+valveClosedGapMs+1);
 }
 // Poisson pressing at rate r: P(reward in a cycle) = 1 - (1-exp(-rT))/(rT).
 double rT=(double)presses.size()/(sessionMs/1000.0)*(T/1000.0);
 double predicted=1.0-(1.0-std::exp(-rT))/rT;
 std::cout<<"  T="<<T/1000<<" s, presses="<<presses.size()<<" ("<<presses.size()/60.0<<"/min), cycles="
  <<cycles.size()<<", rewards="<<rewarded<<" ("<<(double)rewarded/cycles.size()
  <<" per cycle; Poisson prediction "<<predicted<<"), mean offset="<<meanOffset/1000
  <<" s, boundary presses="<<boundary<<"\n";
 assert(std::fabs((double)rewarded/cycles.size()-predicted)<0.12);
 assert(std::fabs(meanOffset-T/2.0)<0.2*T);
}

void testLegacyTasksUnaffected() {
 resetVi();cmd("SET_VI,30000,1000,8000,1000,0,7");
 assert(cmd("SET_TASK,IMMEDIATE")=="ACK_TASK,IMMEDIATE\r\n");
 cmd("SET_ACTIVE,LEVER2");assert(cmd("START")=="ACK_START\r\n");
 handlePress(2,1100);runTo(1101);
 assert(Serial.output.find("PRESS,1,2,1,1100\r\n")!=std::string::npos);
 assert(Serial.output.find("VI_")==std::string::npos && viCycle==0);
 runTo(1100+solenoidMs+10);assert(cmd("STOP")=="ACK_STOP\r\n");
}

int main() {
 testConfiguration();
 testScheduleAndClassification();
 testBoundaryPressRollsCycleFirst();
 testToneOffAndImmediateReward();
 testConsecutiveRewardsDoNotOverlap();
 testTimeout();
 testStopCancelsPendingReward();
 testClockWrap();
 testLegacyTasksUnaffected();
 std::cout<<"One-hour simulated sessions against the REACHER availability-window rule:\n";
 testPoissonSessionMatchesReference(15000,0.05,101);
 testPoissonSessionMatchesReference(30000,0.05,202);
 testPoissonSessionMatchesReference(30000,0.5,303);
 testPoissonSessionMatchesReference(30000,3.0,404);
 std::cout<<"VI configuration, schedule, reward timing, timeout, STOP and wrap checks passed.\n";
}

