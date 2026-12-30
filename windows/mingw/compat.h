// Flutter's headers print a unique_ptr, which the standard library can do only
// from C++20 on. In C++20 mode GCC cannot compile their EncodableValue.
#pragma once
#include <memory>
#include <ostream>

namespace std {
template <class Char, class Traits, class T, class D>
basic_ostream<Char, Traits>& operator<<(basic_ostream<Char, Traits>& out,
                                        const unique_ptr<T, D>& pointer) {
  return out << pointer.get();
}
}  // namespace std
