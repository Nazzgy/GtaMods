using System;

static class Checks {
 public static void Require(bool value,string label){
  if(!value)throw new Exception(label);
 }
}
