/*
    RemoveShadows.fx - Shader para ReShade (5.x / 6.x)
    Clareia/remove sombras da imagem final (shadow lift adaptativo).

    Como funciona:
      1) Detecta sombras de 2 jeitos: pixels escuros (absoluto) e pixels
         mais escuros que a vizinhança (local).
      2) Clareia só essas áreas com uma curva gama, preservando as luzes.
      3) Opcional: limita o efeito por distância usando o depth buffer.

    Obs.: ReShade é pós-processamento, então ele não "apaga" a sombra do
    motor do jogo, apenas clareia as áreas sombreadas.
*/

#include "ReShade.fxh"

uniform float Strength <
    ui_type = "slider";
    ui_label = "Força";
    ui_tooltip = "Quanto as sombras são clareadas.";
    ui_min = 0.0; ui_max = 3.0; ui_step = 0.01;
> = 1.2;

uniform float Threshold <
    ui_type = "slider";
    ui_label = "Limite de luminância";
    ui_tooltip = "Abaixo desse brilho o pixel é tratado como sombra.";
    ui_min = 0.05; ui_max = 0.8; ui_step = 0.01;
> = 0.35;

uniform float Softness <
    ui_type = "slider";
    ui_label = "Suavidade da transição";
    ui_min = 0.01; ui_max = 0.5; ui_step = 0.01;
> = 0.20;

uniform float LocalWeight <
    ui_type = "slider";
    ui_label = "Detecção local (sombras projetadas)";
    ui_tooltip = "Pega áreas mais escuras que o entorno, mesmo em cenas claras.";
    ui_min = 0.0; ui_max = 1.0; ui_step = 0.01;
> = 0.6;

uniform float LocalRadius <
    ui_type = "slider";
    ui_label = "Raio da detecção local (px)";
    ui_min = 2.0; ui_max = 60.0; ui_step = 1.0;
> = 20.0;

uniform float LocalSens <
    ui_type = "slider";
    ui_label = "Sensibilidade local";
    ui_min = 0.5; ui_max = 8.0; ui_step = 0.1;
> = 3.0;

uniform float ColorRestore <
    ui_type = "slider";
    ui_label = "Compensar saturação";
    ui_tooltip = "Evita que as áreas clareadas fiquem lavadas/acinzentadas.";
    ui_min = 0.0; ui_max = 1.0; ui_step = 0.01;
> = 0.3;

uniform bool UseDepth <
    ui_label = "Limitar por profundidade";
    ui_tooltip = "Requer depth buffer configurado corretamente no ReShade.";
> = false;

uniform float DepthLimit <
    ui_type = "slider";
    ui_label = "Distância máxima do efeito";
    ui_min = 0.0; ui_max = 1.0; ui_step = 0.01;
> = 0.8;

uniform bool ShowMask <
    ui_label = "Mostrar máscara de sombras (debug)";
> = false;

float Luma(float3 c)
{
    return dot(c, float3(0.2126, 0.7152, 0.0722));
}

float LocalAverageLuma(float2 uv)
{
    static const float2 dirs[12] = {
        float2( 1.0,  0.0), float2( 0.866,  0.5), float2( 0.5,  0.866),
        float2( 0.0,  1.0), float2(-0.5,  0.866), float2(-0.866,  0.5),
        float2(-1.0,  0.0), float2(-0.866, -0.5), float2(-0.5, -0.866),
        float2( 0.0, -1.0), float2( 0.5, -0.866), float2( 0.866, -0.5)
    };

    float sum = 0.0;
    [unroll]
    for (int i = 0; i < 12; i++)
    {
        float2 o = dirs[i] * ReShade::PixelSize * LocalRadius;
        sum += Luma(tex2Dlod(ReShade::BackBuffer, float4(uv + o, 0, 0)).rgb);
        sum += Luma(tex2Dlod(ReShade::BackBuffer, float4(uv + o * 0.5, 0, 0)).rgb);
    }
    return sum / 24.0;
}

float3 PS_RemoveShadows(float4 pos : SV_Position, float2 uv : TEXCOORD) : SV_Target
{
    float3 color = tex2D(ReShade::BackBuffer, uv).rgb;
    float luma = Luma(color);

    // Sombra absoluta: pixel escuro
    float darkMask = 1.0 - smoothstep(Threshold - Softness, Threshold + Softness, luma);

    // Sombra local: pixel mais escuro que a vizinhança
    float localAvg = LocalAverageLuma(uv);
    float localMask = saturate((localAvg - luma) * LocalSens);

    float mask = lerp(darkMask, max(darkMask, localMask), LocalWeight);

    if (UseDepth)
    {
        float depth = ReShade::GetLinearizedDepth(uv);
        mask *= 1.0 - smoothstep(DepthLimit - 0.05, DepthLimit, depth);
    }

    if (ShowMask)
        return mask.xxx;

    // Curva gama: clareia sombras sem estourar as luzes
    float gammaExp = 1.0 / (1.0 + mask * Strength);
    float3 lifted = pow(max(color, 0.0001), gammaExp);

    // Compensa perda de saturação nas áreas clareadas
    float newLuma = Luma(lifted);
    lifted = lerp(newLuma.xxx, lifted, 1.0 + ColorRestore * mask);

    return saturate(lifted);
}

technique RemoveShadows
<
    ui_label = "Remover Sombras";
    ui_tooltip = "Clareia sombras adaptativamente (global + local).";
>
{
    pass
    {
        VertexShader = PostProcessVS;
        PixelShader = PS_RemoveShadows;
    }
}
