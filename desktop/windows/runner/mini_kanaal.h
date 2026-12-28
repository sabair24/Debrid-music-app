#ifndef RUNNER_MINI_KANAAL_H_
#define RUNNER_MINI_KANAAL_H_

// Tussen lib/mini/mini_venster.dart en het venster van de mini-speler (mini.h): "debridmusic/mini".

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>

#include <memory>

#include "mini.h"

class MiniKanaal {
 public:
  MiniKanaal(HWND hoofdvenster, flutter::BinaryMessenger* messenger);
  ~MiniKanaal();

  MiniKanaal(const MiniKanaal&) = delete;
  MiniKanaal& operator=(const MiniKanaal&) = delete;

  // Elk bericht van het hoofdvenster: de schermen kunnen veranderd zijn.
  void Bericht(UINT bericht);

 private:
  void Meld(const Mini::Gebeurtenis& g);
  bool Teken(const flutter::EncodableMap& m);

  int breed_ = 0, hoog_ = 0;  // Op schaal 1.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> kanaal_;
  std::unique_ptr<Mini> mini_;
};

#endif  // RUNNER_MINI_KANAAL_H_
