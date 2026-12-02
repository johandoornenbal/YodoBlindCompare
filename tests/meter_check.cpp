#include <ysfx.h>
#include <array>
#include <cmath>
#include <iostream>

int main(int argc, char** argv) {
    if (argc != 2 && argc != 3) return 2;
    const bool mono = argc == 3;
    auto* config = ysfx_config_new();
    auto* effect = ysfx_new(config);
    ysfx_config_free(config);
    if (!ysfx_load_file(effect, argv[1], 0) || !ysfx_compile(effect, 0)) return 3;

    constexpr unsigned rate = 48000, frames = 256;
    ysfx_set_sample_rate(effect, rate);
    ysfx_set_block_size(effect, frames);
    ysfx_slider_set_value(effect, 0, -6);
    ysfx_slider_set_value(effect, 1, 123);
    ysfx_init(effect);
    ysfx_time_info_t time{};
    time.playback_state = ysfx_playback_playing;
    time.tempo = 120;
    time.time_signature[0] = time.time_signature[1] = 4;
    ysfx_set_time_info(effect, &time);
    std::array<float, frames> sine{}, left{}, right{}, sequence{}, energy{};
    const float* in[]{sine.data(), sine.data()};
    float* out[]{left.data(), right.data(), sequence.data(), energy.data()};
    for (unsigned offset = 0; offset < rate * 4; offset += frames) {
        for (unsigned i = 0; i < frames; ++i)
            sine[i] = static_cast<float>(.1 * std::sin((offset + i) * 2 * std::acos(-1.) * 1000 / rate));
        ysfx_process_float(effect, in, out, mono ? 1 : 2, 4, frames);
    }
    const auto reported = -.691 + 10 * std::log10(energy.back());
    if (sequence.back() != 37 || std::abs(reported + (mono ? 23.01 : 20.)) > .1) {
        std::cerr << "Unexpected pre-gain loudness or window count: " << reported << ", " << sequence.back() << '\n';
        return 4;
    }
    for (unsigned i = 0; i < frames; ++i)
        if (std::abs(left[i] - sine[i] * std::pow(10., -6. / 20)) > 1e-6 || (mono ? right[i] != 0 : left[i] != right[i])) return 5;
    ysfx_free(effect);
    std::cout << (mono ? "JSFX mono pre-gain meter: " : "JSFX stereo pre-gain meter: ") << reported << " LUFS, -6 dB output gain verified\n";
}
