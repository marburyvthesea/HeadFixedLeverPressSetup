// Host checks for the RI task (random interval with a trial-onset buzzer).
// Default build: the unified sketch, legacy records and BATCH transport.
//   g++ -std=c++17 -O1 -Wall -Wextra -Werror -I tests tests/ri_controller_test.cpp -o /tmp/ri_controller_test
// -DRI_PRIOR_SKETCH='"<path>/leverTaskControllerRI.ino"' runs the legacy-record
// checks against the earlier standalone RI sketch instead.
#include <cassert>
#include <climits>
#include <cmath>
#include <iostream>
#include <random>
#include <sstream>
#include <string>
#include <vector>
#ifdef RI_PRIOR_SKETCH
#include RI_PRIOR_SKETCH
#else
#include "../leverTaskControllerWindow/leverTaskControllerWindow.ino"
#endif

void resetRi(unsigned long start=1000) {
 taskMode=IMMEDIATE;trialState=NO_TRIAL;activeLever=0;
 sessionActive=stopPending=valveActive=valveGapActive=false;
 valveStartedAt=valveClosedAt=0;
 trialWindowMs=15000;trialPauseMs=1000;buzzerMs=500;buzzerHz=4000;
 trialNumber=trialStartedAt=trialGapStartedAt=0;
 trialLever1=trialLever2=trialActivePresses=0;continueRequested=false;
 windowConfigured=riConfigured=riHarvested=false;windowRngState=1;
 riArmOffsetMs=riHarvestOffsetMs=0;preArmL1=preArmL2=postArmL1=postArmL2=0;
 queueHead=queueTail=queueCount=0;pressNumber=0;commandLength=0;commandOverflow=false;
#ifndef RI_PRIOR_SKETCH
 primeActive=omissionPressEvents=false;omissionConfigured=viConfigured=false;
 batchLogging=batchReadPending=false;batchReadTarget=0;batchPressCount=0;batchDropped=0;
 batchSnapshot={};batchDeferredError=nullptr;
#endif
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
std::string runTo(unsigned long time) {
 auto before=Serial.output.size();
 assert(time-mockNow<86400000UL); // forward only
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
std::string str(unsigned long v){return std::to_string(v);}
std::vector<std::string> split(const std::string &line) {
 std::vector<std::string> out;std::istringstream in(line);std::string field;
 while(std::getline(in,field,',')){
  while(!field.empty() && (field.back()=='\r' || field.back()=='\n'))field.pop_back();
  out.push_back(field);
 }
 return out;
}
std::vector<std::vector<std::string>> records(const std::string &text,const std::string &kind) {
 std::vector<std::vector<std::string>> out;std::istringstream in(text);std::string line;
 while(std::getline(in,line)){auto f=split(line);if(!f.empty() && f[0]==kind)out.push_back(f);}
 return out;
}
// Configure RI with LEVER2 selected and start; returns the START output.
std::string startRi(unsigned long capMs,unsigned long meanMs,unsigned long seed,
                    const char *active="LEVER2",bool batch=false) {
 assert(cmd("SET_TASK,RI")=="ACK_TASK,RI\r\n");
 assert(cmd(std::string("SET_ACTIVE,")+active)==std::string("ACK_ACTIVE,")+active+"\r\n");
 std::string trial=str(capMs)+",1000,500,4000";
 assert(cmd("SET_TRIAL,"+trial)=="ACK_TRIAL,"+trial+"\r\n");
 std::string ri=str(meanMs)+","+str(seed);
 assert(cmd("SET_RI,"+ri)=="ACK_RI,"+ri+"\r\n");
#ifndef RI_PRIOR_SKETCH
 if(batch)assert(cmd("SET_PRESS_LOG,BATCH")=="ACK_PRESS_LOG,BATCH,1024,"+str(solenoidMs)+"\r\n");
#else
 assert(!batch);
#endif
 return cmd("START");
}

void testConfiguration() {
 resetRi();
 assert(cmd("SET_TASK,RI")=="ACK_TASK,RI\r\n");
 assert(cmd("START")=="ERROR,CONFIGURE_RI_BEFORE_START\r\n" && !sessionActive);
 assert(cmd("SET_TRIAL,120000,1000,500,4000")=="ACK_TRIAL,120000,1000,500,4000\r\n");
 for(auto bad:{"SET_RI,99,1","SET_RI,120001,1","SET_RI,30000,0","SET_RI,30000",
   "SET_RI,30000,1,2","SET_RI,,1","SET_RI,30000,1x","SET_RI,30000,2147483647"}) {
  assert(cmd(bad)=="ERROR,INVALID_RI_SETTINGS\r\n" && !riConfigured);
 }
 assert(cmd("SET_RI,30000,7")=="ACK_RI,30000,7\r\n" && riConfigured && riMeanIntervalMs==30000);
 // The mean is bounded by the cap, so a new SET_TRIAL requires SET_RI again.
 cmd("SET_TRIAL,60000,1000,500,4000");
 assert(!riConfigured && cmd("START")=="ERROR,CONFIGURE_RI_BEFORE_START\r\n");
 assert(cmd("SET_RI,60000,7")=="ACK_RI,60000,7\r\n");
 assert(cmd("SET_RI,60001,7")=="ERROR,INVALID_RI_SETTINGS\r\n");
}

void testLegacyTrialSequence() {
 resetRi();
 const unsigned long cap=120000;
 auto text=startRi(cap,30000,12345);
 unsigned long t1=1000,arm=riArmOffsetMs;
 assert(text=="ACK_START\r\nRI_START,1,1000,"+str(arm)+"\r\n");
 assert(arm>=100 && arm<cap-5000);               // this seed arms inside the trial
 // Buzzer at trial onset only.
 assert(mockToneCount==1 && mockToneHz==4000 && mockToneMs==500 && mockToneAt==t1);
 // Arming is silent: no serial output, no tone, no valve activity around it.
 assert(runTo(t1+arm+3).empty());
 assert(mockToneCount==1 && mockPins[solenoidPin]==LOW && mockRisingEdges[solenoidPin]==0);
 resetRi();startRi(cap,30000,12345);assert(riArmOffsetMs==arm);
 // One millisecond before arming: counted, no consequence, timer not reset.
 assert(pressAt(2,t1+arm-1).empty());
 assert(!valveActive && trialState==TRIAL_RUNNING && preArmL2==1 && riArmOffsetMs==arm);
 // An armed press on the unselected lever does not harvest.
 assert(pressAt(1,t1+arm+5).empty() && !valveActive && postArmL1==1);
 // First selected press at/after arming: valve opens in the same call, trial ends.
 unsigned long harvest=t1+arm+10;
 text=pressAt(2,harvest);
 assert(valveActive && mockPins[solenoidPin]==HIGH && valveStartedAt==harvest);
 assert(mockRisingEdges[solenoidPin]==1 && trialState==WAIT_REWARD && mockToneCount==1);
 assert(text=="RI_END,1,3,1,1,1,2,1,1000,"+str(harvest)+","+str(arm)+","+str(arm+10)+",0,1,1,1\r\n");
 // The trial is over: further presses are ignored and cannot earn a second pulse.
 assert(pressAt(2,harvest+30).empty() && trialLever2==2);
 runTo(harvest+solenoidMs-1);assert(valveActive);
 runTo(harvest+solenoidMs);assert(!valveActive && mockPins[solenoidPin]==LOW);
 // No next trial without CONTINUE; with it, the pause runs from the pulse end.
 assert(runTo(harvest+solenoidMs+3000).empty() && trialNumber==1);
 assert(cmd("CONTINUE")=="ACK_CONTINUE,1\r\n");
 unsigned long t2=mockNow+1;
 text=runTo(t2);
 unsigned long arm2=riArmOffsetMs;
 assert(text=="RI_START,2,"+str(t2)+","+str(arm2)+"\r\n" && mockToneCount==2);
 // Trial 2: pre-arming presses only (or none when armed at once), then the cap.
 if(arm2>50)assert(pressAt(2,t2+arm2/2).empty());
 text=runTo(t2+cap-1);assert(text.empty() && trialState==TRIAL_RUNNING);
 text=runTo(t2+cap);
 unsigned long n2=arm2>50?1:0;
 assert(text=="RI_END,2,"+str(n2)+",0,0,0,"+str(n2)+",0,"+str(t2)+","+str(t2+cap)+","+str(arm2)+",0,0,"+str(n2)+",0,0\r\n");
 assert(!valveActive && mockRisingEdges[solenoidPin]==1);
 // A press exactly at the cap arrives after the trial has closed.
 assert(pressAt(2,t2+cap).empty() && !valveActive);
 assert(cmd("CONTINUE")=="ACK_CONTINUE,2\r\n");
 runTo(t2+cap+1000);assert(trialNumber==3 && trialState==TRIAL_RUNNING);
 unsigned long t3=trialStartedAt,arm3=riArmOffsetMs;
 runTo(t3+7);
 text=cmd("STOP");
 assert(text=="RI_ABORT,3,0,0,0,0,0,0,"+str(t3)+","+str(t3+7)+","+str(arm3)+",0,0,0,0,0\r\nACK_STOP\r\n");
 assert(!sessionActive && !valveActive);
 // Same seed, same schedule.
 text=cmd("START");
 assert(text=="ACK_START\r\nRI_START,1,"+str(mockNow)+","+str(arm)+"\r\n");
}

void testNeverArmedTrial() {
 // Cap equal to the mean: about 37% of draws exceed it and report armOffset==cap.
 resetRi();startRi(1000,1000,3,"BOTH");
 unsigned capped=0,armed=0;
 for(int k=0;k<200;k++){
  unsigned long start=trialStartedAt,arm=riArmOffsetMs;assert(arm<=1000);
  if(arm==1000){
   capped++;
   // Pressing right up to the cap never pays in an unarmed trial.
   assert(pressAt(1,start+999).empty() && !valveActive);
   auto end=records(runTo(start+1000),"RI_END");
   assert(end.size()==1 && end[0][4]=="0" && end[0][10]=="1000" && end[0][11]=="0");
  } else {
   armed++;
   auto end=records(pressAt(2,start+arm),"RI_END"); // arming millisecond itself pays
   assert(end.size()==1 && end[0][4]=="1" && end[0][10]==str(arm) && end[0][11]==str(arm));
   assert(valveActive);runTo(mockNow+solenoidMs);
  }
  assert(cmd("CONTINUE").rfind("ACK_CONTINUE,",0)==0);
  runTo(mockNow+1000);assert(trialState==TRIAL_RUNNING && trialNumber==(unsigned long)k+2);
 }
 std::cout<<"  cap = mean: "<<capped<<" of 200 trials never armed (expected about "<<200*std::exp(-1.0)<<")\n";
 assert(capped>50 && capped<100 && armed+capped==200);
}

void testExponentialDistribution() {
 // The arming latency must be exponential: constant hazard, memoryless.
 windowRngState=20261207;
 const unsigned long tau=30000,n=400000;
 std::vector<unsigned long> draws(n);double sum=0;unsigned long largest=0;
 for(auto &d:draws){d=drawExponentialMs(tau,3600000UL);sum+=d;largest=std::max(largest,d);}
 auto surviving=[&](double t){unsigned long c=0;for(auto d:draws)c+=d>=t;return (double)c;};
 double mean=sum/n;
 std::cout<<"  exponential draw: mean "<<mean/1000<<" s for tau 30 s, longest "<<largest/1000.0<<" s\n";
 assert(std::fabs(mean-tau)<0.01*tau && largest<3600000UL);
 std::cout<<"  hazard x tau by quarter-tau bin:";
 for(int k=0;k<12;k++){
  double a=k*tau/4.0,b=(k+1)*tau/4.0,hazard=-std::log(surviving(b)/surviving(a))/0.25;
  std::cout<<" "<<std::round(hazard*1000)/1000;
  assert(std::fabs(hazard-1.0)<0.04);           // flat at 1/tau
 }
 std::cout<<"\n";
 for(double m:{0.5,1.0,2.0,4.0})assert(std::fabs(surviving(m*tau)/n-std::exp(-m))<0.004);
 // Memoryless: waiting tau already tells nothing about the remaining wait.
 double conditional=surviving(1.5*tau)/surviving(tau),fresh=surviving(0.5*tau)/n;
 assert(std::fabs(conditional-fresh)<0.01);
 // Censoring: with cap = 4 tau, exp(-4) of trials return the cap (never arm).
 unsigned long capped=0;
 for(unsigned long k=0;k<n;k++)capped+=drawExponentialMs(tau,4*tau)==4*tau;
 std::cout<<"  cap = 4 tau: "<<100.0*capped/n<<"% of draws never arm (exp(-4) = "<<100*std::exp(-4.0)<<"%)\n";
 assert(std::fabs((double)capped/n-std::exp(-4.0))<0.002);
}

void testSimulatedSession(double pressesPerSecond,unsigned seed) {
 // Random pressing on both levers through the real pin/debounce path.
 resetRi();
 const unsigned long cap=120000,tau=30000,sessionMs=3600000UL,holdMs=40,minGapMs=40;
 startRi(cap,tau,seed);
 std::mt19937 gen(seed);std::exponential_distribution<double> gap(pressesPerSecond/1000.0);
 std::bernoulli_distribution useLever2(0.7);
 unsigned long nextDown=mockNow+minGapMs+(unsigned long)gap(gen),up=0;bool down=false;byte which=2;
 std::vector<std::pair<unsigned long,byte>> detected;      // every debounced press
 unsigned long seenL1=0,seenL2=0;
 while(mockNow<1000+sessionMs){
  mockNow++;
  if(!down && mockNow>=nextDown){
   down=true;up=mockNow+holdMs;which=useLever2(gen)?2:1;Lever &l=which==2?lever2:lever1;
   mockPins[l.noPin]=LOW;mockPins[l.ncPin]=HIGH;
  } else if(down && mockNow>=up){
   down=false;nextDown=mockNow+minGapMs+(unsigned long)gap(gen);Lever &l=which==2?lever2:lever1;
   mockPins[l.noPin]=HIGH;mockPins[l.ncPin]=LOW;
  }
  bool was1=lever1.armed,was2=lever2.armed;
  loop();
  if(was1 && !lever1.armed)detected.push_back({mockNow,1});
  if(was2 && !lever2.armed)detected.push_back({mockNow,2});
  (void)seenL1;(void)seenL2;
  if(trialState==TRIAL_GAP && !continueRequested)assert(cmd("CONTINUE").rfind("ACK_CONTINUE,",0)==0);
 }
 cmd("STOP");runTo(mockNow+1000);
 auto starts=records(Serial.output,"RI_START"),ends=records(Serial.output,"RI_END");
 assert(Serial.output.find("ERROR")==std::string::npos && ends.size()>=10);
 unsigned long rewards=0,unarmed=0;double latency=0;
 for(size_t k=0;k<ends.size();k++){
  unsigned long start=std::stoul(starts[k][2]),arm=std::stoul(starts[k][3]),end=std::stoul(ends[k][9]);
  assert(std::stoul(ends[k][8])==start && std::stoul(ends[k][10])==arm);
  // Independent rule: the first selected (lever 2) press at/after arming, before the cap.
  bool expected=false;unsigned long when=0,total=0;
  for(auto &p:detected){
   if(p.first<start || p.first>=start+cap)continue;
   if(expected && p.first>when)break;
   total++;
   if(p.second==2 && p.first-start>=arm){expected=true;when=p.first;}
  }
  bool water=ends[k][4]=="1";
  assert(water==expected && std::stoul(ends[k][2])==total);
  if(water){
   rewards++;latency+=when-start-arm;
   assert(end==when && std::stoul(ends[k][11])==when-start);   // trial ends at the harvest
  } else {
   assert(end==start+cap && ends[k][11]=="0");
   unarmed+=arm==cap;
  }
 }
 assert(mockRisingEdges[solenoidPin]==rewards);
 std::cout<<"  "<<pressesPerSecond*60<<" presses/min: "<<ends.size()<<" trials, "<<rewards<<" rewards, "
  <<unarmed<<" never armed, mean arming-to-harvest "<<latency/std::max(1UL,rewards)/1000<<" s\n";
}

#ifndef RI_PRIOR_SKETCH
void testOpenUnitIntervalEndpoints() {
 // These xorshift states map to the two extreme nonzero uint32 outputs.
 // A float conversion used to round UINT32_MAX to exactly1, outside (0,1).
 windowRngState=1584200935U;
 const double high=drawUnitInterval();
 assert(windowRngState==UINT32_MAX && high>0.0 && high<1.0);
 windowRngState=4071982377U;
 const double low=drawUnitInterval();
 assert(windowRngState==1U && low>0.0 && low<1.0);
}
void testHeldEarlyPressNeedsNewEdge() {
 resetRi();startRi(120000,30000,12345,"LEVER2",true);
 const auto start=trialStartedAt,arm=riArmOffsetMs;
 assert(arm>100);
 runTo(start+20); // Stable RELEASED arms edge detection.
 mockPins[lever2.noPin]=LOW;mockPins[lever2.ncPin]=HIGH;
 runTo(start+arm+50); // Holding across arming cannot harvest.
 assert(!valveActive && !riHarvested && batchPressCount==1 && preArmL2==1);
 assert(trialStartedAt==start && riArmOffsetMs==arm && trialActivePresses==0);
 mockPins[lever2.noPin]=HIGH;mockPins[lever2.ncPin]=LOW;
 runTo(start+arm+80);
 assert(lever2.armed);
 mockPins[lever2.noPin]=LOW;mockPins[lever2.ncPin]=HIGH;
 runTo(start+arm+100);
 assert(valveActive && riHarvested && batchPressCount==2 && trialActivePresses==1);
 // The changed GPIO is first sampled on the next loop tick, then debounced.
 assert(valveStartedAt==start+arm+81+debounceMs && batchSnapshot.endMs==(uint32_t)valveStartedAt);
 assert(mockRisingEdges[solenoidPin]==1 && batchSnapshot.water && batchSnapshot.completed);
}
void testRiClockWrapAndOmissionLimitIsolation() {
 resetRi(ULONG_MAX-1000);
 cmd("SET_TASK,OMISSION");cmd("SET_OMISSION_LIMITS,1,1");
 startRi(120000,30000,12345,"LEVER1",true);
 assert(omissionRewardLimit==0 && omissionSessionDurationMs==0);
 const auto start=trialStartedAt,arm=riArmOffsetMs;
 const auto harvest=start+arm+10;
 pressAt(1,harvest);
 assert(valveActive && riHarvested && trialActivePresses==1);
 assert(batchSnapshot.startMs==(uint32_t)start && batchSnapshot.endMs==(uint32_t)harvest);
 assert(batchSnapshot.windowStart==arm && batchSnapshot.water && batchPressCount==1);
 assert((batchPressWords[0]>>1)==arm+10);
 runTo(harvest+solenoidMs);assert(!valveActive && mockRisingEdges[solenoidPin]==1);
}
std::string ask(const std::string &request){auto reply=cmd(request);assert(!reply.empty() && reply.size()<64);return reply;}
void testBatchTransport() {
 resetRi();
 const unsigned long cap=120000;
 mockAllowWrite=[](){return !batchCritical();};  // any USB write while critical fails
 assert(startRi(cap,30000,12345,"LEVER2",true)=="ACK_START\r\n");
 unsigned long t1=1000,arm=riArmOffsetMs;assert(arm>=100 && arm<cap-5000);
 auto size=Serial.output.size();unsigned writes=Serial.writeCalls;
 assert(cmd("GET_BATCH").empty() && batchReadPending);
 pressAt(2,t1+arm/2);pressAt(1,t1+arm+5);
 unsigned long harvest=t1+arm+10;pressAt(2,harvest);
 assert(valveActive && valveStartedAt==harvest && mockRisingEdges[solenoidPin]==1);
 pressAt(2,harvest+50);                           // after the harvest: not captured
 runTo(harvest+solenoidMs-1);
 assert(Serial.output.size()==size && Serial.writeCalls==writes && mockToneCount==1);
 // The pending pull is answered only once the pulse has finished.
 assert(runTo(harvest+solenoidMs)=="BATCH_READY,1,3,0,1,1,0\r\n");
 assert(ask("GET_META,1")=="META,1,1000,"+str(harvest)+"\r\n");
 assert(ask("GET_COUNTS,1")=="COUNTS,1,1,2,1\r\n");
 assert(ask("GET_WINDOW,1")=="WINDOW,1,"+str(arm)+","+str(cap)+"\r\n");
 assert(ask("GET_CONTEXT,1")=="CONTEXT,1,RI,LEVER2,"+str(solenoidMs)+"\r\n");
 assert(ask("GET_PRESS,1,1")=="PRESS_DATA,1,1,"+str(((arm/2)<<1)|1)+","+str((arm+5)<<1)+","+
   str(((arm+10)<<1)|1)+"\r\n");
 assert(cmd("CONTINUE")=="ERROR,DATA_PENDING\r\n");
 assert(ask("ACK_BATCH,1")=="ACK_BATCH,1\r\n" && ask("CONTINUE")=="ACK_CONTINUE,1\r\n");
 // Trial 2 runs to the cap without a selected press after arming: no reward.
 runTo(mockNow+1000);assert(trialNumber==2 && trialState==TRIAL_RUNNING && mockToneCount==2);
 unsigned long t2=trialStartedAt,arm2=riArmOffsetMs;
 size=Serial.output.size();
 if(arm2<cap-10)pressAt(1,t2+arm2+1);            // unselected lever, armed: no harvest
 runTo(t2+cap-1);assert(Serial.output.size()==size && !valveActive);
 runTo(t2+cap);assert(trialState!=TRIAL_RUNNING && mockRisingEdges[solenoidPin]==1);
 unsigned long n2=arm2<cap-10?1:0;
 assert(ask("GET_BATCH")=="BATCH_READY,2,"+str(n2)+",0,1,0,0\r\n");
 assert(ask("GET_META,2")=="META,2,"+str(t2)+","+str(t2+cap)+"\r\n");
 assert(ask("GET_COUNTS,2")=="COUNTS,2,"+str(n2)+",0,0\r\n");
 assert(ask("GET_WINDOW,2")=="WINDOW,2,"+str(arm2)+","+str(cap)+"\r\n");
 ask("ACK_BATCH,2");ask("CONTINUE");runTo(mockNow+1000);assert(trialNumber==3);
 // STOP mid-trial: aborted snapshot, no reward, retained until acknowledged.
 unsigned long t3=trialStartedAt;pressAt(1,t3+20);runTo(t3+40);
 assert(cmd("STOP")=="ACK_STOP\r\n");
 assert(ask("GET_BATCH")=="BATCH_READY,3,1,0,0,0,0\r\n");
 assert(ask("GET_META,3")=="META,3,"+str(t3)+","+str(t3+40)+"\r\n");
 assert(cmd("START")=="ERROR,DATA_PENDING\r\n");
 ask("ACK_BATCH,3");
}
void testBatchOverflowNeverPays() {
 resetRi();startRi(120000,30000,12345,"LEVER2",true);
 riArmOffsetMs=5000;unsigned long t1=trialStartedAt;
 for(unsigned long k=0;k<1024;k++)handlePress(2,t1+10+k);       // all before arming
 assert(batchPressCount==1024 && trialState==TRIAL_RUNNING && sessionActive);
 // The overflowing press is also an armed, selected press: it must not pay.
 mockNow=t1+6000;handlePress(2,mockNow);
 assert(!sessionActive && !valveActive && mockRisingEdges[solenoidPin]==0 && batchDropped==1);
 assert(cmd("GET_BATCH")=="BATCH_READY,1,1024,1,0,0,0\r\n");
 assert(cmd("GET_COUNTS,1")=="COUNTS,1,0,1025,0\r\n");
}
void testOtherBatchTasksUnchanged() {
 resetRi();
 cmd("SET_TASK,WINDOW");cmd("SET_ACTIVE,LEVER2");cmd("SET_TRIAL,1000,100,100,4000");
 cmd("SET_WINDOW,200,200,300,300,1");cmd("SET_PRESS_LOG,BATCH");cmd("START");
 handlePress(2,1250);runTo(2000);
 assert(valveActive && valveStartedAt==2000);     // WINDOW still pays at trial end
 runTo(2000+solenoidMs);
 assert(cmd("GET_CONTEXT,1")=="CONTEXT,1,WINDOW,LEVER2,"+str(solenoidMs)+"\r\n");
 assert(cmd("GET_WINDOW,1")=="WINDOW,1,200,500\r\n");
}
#endif

int main() {
 testConfiguration();testLegacyTrialSequence();testNeverArmedTrial();
 testExponentialDistribution();
 std::cout<<"One-hour simulated sessions (cap 120 s, mean 30 s):\n";
 testSimulatedSession(0.1,11);testSimulatedSession(1.0,22);
#ifndef RI_PRIOR_SKETCH
 testOpenUnitIntervalEndpoints();testHeldEarlyPressNeedsNewEdge();testRiClockWrapAndOmissionLimitIsolation();
 testBatchTransport();testBatchOverflowNeverPays();testOtherBatchTasksUnchanged();
 std::cout<<"RI configuration, silent arming, immediate harvest, cap, distribution and BATCH checks passed.\n";
#else
 std::cout<<"Earlier leverTaskControllerRI sketch: RI configuration, silent arming, immediate harvest, cap and distribution checks passed.\n";
#endif
}

