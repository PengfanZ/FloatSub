#include "QwenASR.h"
#include <mlx/mlx.h>
#include <algorithm>
#include <cmath>
#include <string>
#include <vector>

namespace mx = mlx::core;
using mx::array;
using std::string;
using std::vector;

namespace {
// Slaney-normalized triangular filters for the checkpoint's 128-bin frontend.
array melBank() {
    double hz[130];
    const double step = std::log(6.4) / 27;
    for (int i = 0; i < 130; ++i) {
        double mel = i * (15 + std::log(8) / step) / 129;
        hz[i] = mel < 15 ? mel * 200 / 3 : 1000 * std::exp((mel - 15) * step);
    }
    vector<float> filters(201 * 128);
    for (int i = 0; i < 128; ++i) {
        double a = hz[i], b = hz[i+1], c = hz[i+2];
        for (int j = 0; j < 201; ++j) {
            double f = j * 40;
            filters[j*128+i] = std::max(0., std::min((f-a)/(b-a), (c-f)/(c-b))) * 2/(c-a);
        }
    }
    return array(filters.begin(), {201,128}, mx::float32);
}

array gelu(const array& x) {
    return x * (1 + mx::erf(x * 0.70710678118f)) * 0.5f;
}

array heads(const array& x, int count, int width) {
    return mx::transpose(mx::reshape(x, {1,-1,count,width}), {0,2,1,3});
}

array merge(const array& x) {
    return mx::reshape(mx::transpose(x, {0,2,1,3}), {x.shape(2),-1});
}

struct Cache {
    vector<array> keys, values;
    int offset = 0;
};
}

// Dimensions and quantization below are specific to MLX Community's pinned
// Qwen3-ASR 0.6B 4-bit checkpoint. The encoder uses unquantized weights.
struct FSRecognizer {
    std::unordered_map<string,array> weights;
    array filters = melBank();
    array window = 0.5f - 0.5f * mx::cos(mx::arange(400, mx::float32) * (2*M_PI/400));
    const string embedding = "model.embed_tokens";

    explicit FSRecognizer(const char *path) : weights(mx::load_safetensors(path).first) {
        mx::set_cache_limit(128 * 1024 * 1024);
        vector<array> parameters{filters, window};
        for (auto& [name,w] : weights) {
            if (name.starts_with("audio_tower.")) w = mx::astype(w,mx::float32);
            parameters.push_back(w);
        }
        mx::eval(parameters);
    }

    array linear(const array& x, const string& name) const {
        auto y = mx::matmul(x, mx::transpose(weights.at(name+".weight")));
        auto b = weights.find(name+".bias");
        return b == weights.end() ? y : y + b->second;
    }

    array norm(const array& x, const string& name) const {
        return mx::fast::layer_norm(x, weights.at(name+".weight"), weights.at(name+".bias"), 1e-5f);
    }

    array encode(const float *audio, int n) const {
        // Centered 25 ms Hann windows, reflected at the edges, 10 ms hop.
        int frames = n/160;
        vector<float> padded(n+400);
        for (int i=-200; i<n+200; ++i)
            padded[i+200] = audio[i<0 ? -i : (i<n ? i : 2*n-2-i)];
        auto pcm = array(padded.begin(), {n+400}, mx::float32);
        auto windows = mx::as_strided(pcm, {frames,400}, {160,1}, 0);
        auto power = mx::square(mx::abs(mx::fft::rfft(windows*window)));
        auto logmel = mx::log10(mx::maximum(mx::matmul(power,filters), array(1e-10f)));
        auto x = (mx::maximum(logmel, mx::max(logmel)-8) + 4) / 4;

        // Convolve each one-second chunk separately. Position indices reset
        // at chunk boundaries, while attention spans the full utterance.
        int chunks = (frames+99)/100, width = std::min(100,frames);
        if (frames < chunks*width)
            x = mx::concatenate({x,mx::zeros({chunks*width-frames,128})},0);
        x = mx::transpose(mx::reshape(x,{chunks,width,128,1}),{0,2,1,3});
        for (int i=1; i<=3; ++i) {
            string p="audio_tower.conv2d"+std::to_string(i);
            x = gelu(mx::conv2d(x,weights.at(p+".weight"),{2,2},{1,1}) + weights.at(p+".bias"));
        }
        int length=x.shape(2);
        x = mx::reshape(mx::transpose(x,{0,2,3,1}),{chunks,length,7680});
        x = linear(x,"audio_tower.conv_out");
        auto pos = mx::reshape(mx::arange(length,mx::float32),{length,1}) *
                   mx::exp(mx::arange(448,mx::float32)*(-std::log(10000.)/447));
        x = x + mx::concatenate({mx::sin(pos),mx::cos(pos)},1);
        int valid = frames/100*13 + (frames%100+7)/8;
        x = mx::slice(mx::reshape(x,{-1,896}),{0,0},{valid,896});
        for (int windowStart=0; windowStart<valid; windowStart+=104) {
            // Inference attention is local to eight seconds. Live clips fit
            // in one window; file diagnostics can contain several.
            int end=std::min(valid,windowStart+104);
            auto part=mx::slice(x,{windowStart,0},{end,896});
            for (int i=0; i<18; ++i) {
                string p="audio_tower.layers."+std::to_string(i)+".";
                auto h=norm(part,p+"self_attn_layer_norm");
                auto proj=[&](const string& k){return heads(linear(h,p+"self_attn."+k+"_proj"),14,64);};
                auto attn=mx::fast::scaled_dot_product_attention(proj("q"),proj("k"),proj("v"),0.125f);
                part=part+linear(merge(attn),p+"self_attn.out_proj");
                h=norm(part,p+"final_layer_norm");
                part=part+linear(gelu(linear(h,p+"fc1")),p+"fc2");
            }
            x=mx::slice_update(x,part,{windowStart,0},{end,896});
        }
        x=norm(x,"audio_tower.ln_post");
        return mx::astype(linear(gelu(linear(x,"audio_tower.proj1")),"audio_tower.proj2"),mx::bfloat16);
    }

    array embed(const vector<int>& tokens) const {
        auto ids=array(tokens.begin(),{int(tokens.size())},mx::int32);
        auto rows=[&](const string& suffix){return mx::take(weights.at(embedding+suffix),ids,0);};
        return mx::dequantize(rows(".weight"),rows(".scales"),rows(".biases"),64,4);
    }

    array quant(const array& x, const string& p) const {
        return mx::quantized_matmul(x,weights.at(p+".weight"),weights.at(p+".scales"),
                                    weights.at(p+".biases"),true,64,4);
    }

    int next(array x, Cache& cache) const {
        auto rms=[&](const array& y,const string& p){return mx::fast::rms_norm(y,weights.at(p+".weight"),1e-6f);};
        for (int i=0; i<28; ++i) {
            string p="model.layers."+std::to_string(i)+".", a=p+"self_attn.";
            auto h=rms(x,p+"input_layernorm");
            auto rotary=[&](const string& k,int count){
                auto y=heads(quant(h,a+k+"_proj"),count,128);
                return mx::fast::rope(rms(y,a+k+"_norm"),128,false,1000000.f,1.f,cache.offset);
            };
            auto q=rotary("q",16), k=rotary("k",8), v=heads(quant(h,a+"v_proj"),8,128);
            if (cache.offset) {
                k=mx::concatenate({cache.keys[i],k},2);
                v=mx::concatenate({cache.values[i],v},2);
                cache.keys[i]=k;
                cache.values[i]=v;
            } else {
                cache.keys.push_back(k);
                cache.values.push_back(v);
            }
            auto attn=mx::fast::scaled_dot_product_attention(q,k,v,1/std::sqrt(128.f),-1,"causal");
            x=x+quant(merge(attn),a+"o_proj");
            h=rms(x,p+"post_attention_layernorm");
            auto gate=quant(h,p+"mlp.gate_proj");
            x=x+quant(gate*mx::sigmoid(gate)*quant(h,p+"mlp.up_proj"),p+"mlp.down_proj");
        }
        cache.offset+=x.shape(0);
        auto last=mx::slice(x,{x.shape(0)-1,0},{x.shape(0),1024});
        return mx::argmax(quant(rms(last,"model.norm"),embedding)).item<uint32_t>();
    }
};

FSRecognizer *fs_asr_load(const char *path) {
    try { return new FSRecognizer(path); }
    catch (const std::exception& e) { fprintf(stderr,"ASR load: %s\n",e.what()); return nullptr; }
}

void fs_asr_free(FSRecognizer *model) { delete model; }

int fs_asr_decode(FSRecognizer *model, const float *samples, int count,
                  const int32_t *language, int languageCount, int32_t *output, int capacity) {
    if (!model || count < 400 || count > 480000 || capacity < 1) return -1;
    try {
        // Empty system prompt, user audio, assistant prefix. Auto mode lets
        // Qwen generate the language marker instead of forcing a source.
        auto prefix=model->embed({151644,8948,198,151645,198,151644,872,198,151669});
        vector<int> suffix{151670,151645,198,151644,77091,198};
        if (languageCount) {
            suffix.push_back(11528);
            suffix.insert(suffix.end(),language,language+languageCount);
            suffix.push_back(151704);
        }
        auto x=mx::concatenate({prefix,model->encode(samples,count),model->embed(suffix)},0);
        Cache cache;
        int n=0;
        while (n<capacity) {
            int token=model->next(x,cache);
            if (token==151643 || token==151645) break;
            output[n++]=token;
            x=model->embed({token});
        }
        return n;
    } catch (const std::exception& e) {
        fprintf(stderr,"ASR decode: %s\n",e.what());
        return -1;
    }
}
