---
title: "SFT 全注解：从零开始微调 Qwen3-0.6B"
date: 2026-9-20 12:00:00
updated: 2026-10-09 12:00:00
comments: true
lang: zh-CN
categories:
  - AI
  - LLM
tags:
  - SFT
  - LLM 微调
  - ModelScope
  - HuggingFace
  - Qwen3
  - Python
  - Transformers
  - LoRA
  - 深度学习
  - BaseModel
  - CUDA
---

- [引言](#introduction)
- [什么是 LLM 微调](#what-is-llm-fine-tuning)
- [微调的整体流程](#the-fine-tuning-workflow)
  - [模型选择](#model-selection)
  - [数据准备](#data-preparation)
  - [训练方法](#training-methods)
  - [模型验证](#model-validation)
- [实战：从零开始 SFT Qwen3-0.6B](#hands-on-sft-qwen3-06b-from-scratch)
  - [准备：模型与数据](#setup-model-and-data)
  - [第一步：Chat Template](#step-1-chat-template)
  - [第二步：Answer 掩码](#step-2-answer-mask)
  - [第三步：损失函数](#step-3-loss-function)
  - [第四步：训练循环](#step-4-training-loop)
  - [第五步：推理验证](#step-5-inference-verification)
- [陷阱：过拟合与灾难性遗忘](#pitfalls-overfitting-and-catastrophic-forgetting)
- [常见问题](#faq)
- [总结](#summary)

<!--more-->

<a name="introduction"></a>

## 引言

微调（Fine-Tuning）是将通用大语言模型（LLM）适配到特定任务、风格、领域或偏好的关键技术：在一个已经具备通用能力的模型基础上，用目标数据继续训练它的参数。

但在动手微调之前，请先记住一件事：**微调并不总是第一选择**。面对具体任务，应优先尝试轻量级方案——提示工程（Prompt Engineering）或检索增强生成（RAG）。只有当它们达不到预期效果时，才考虑微调。

![先诊断问题：表达不清 → Prompt，缺少知识 → RAG，行为不稳 → 微调，需要执行 → Agent](2-2-1.png)

一个实用的前置建议：如无特殊说明，多数实践指南都推荐从 **Instruct 模型**开始微调，尤其是对话、问答类任务。Instruct 模型已经过指令微调——它"听得懂人话"。你只需用少量领域数据调整它的风格、格式或专业知识，它原有的对话能力不会丢失，训练成本也相对较低。如果数据量很少（比如少于 300 条），选择 Instruct 版本几乎是更稳妥的做法。

<a name="what-is-llm-fine-tuning"></a>

## 什么是 LLM 微调

微调是指在已经预训练好（或已具备通用能力）的模型基础上，用任务特定的数据继续训练其参数，使其适应某个任务、风格、领域或偏好。

其核心价值主要体现在三个方面：

| 价值                 | 含义                                                             |
| -------------------- | ---------------------------------------------------------------- |
| **增强任务执行能力** | 显著提升模型在特定任务上的可靠性与准确性，更好地满足实际应用需求 |
| **定制输出行为**     | 使模型按预期的语气、格式生成内容，保证输出一致、可靠、符合规范   |
| **注入领域知识**     | 将领域术语、规则与业务逻辑内化到模型参数中，增强专业场景下的表现 |

<a name="the-fine-tuning-workflow"></a>

## 微调的整体流程

端到端的微调流程分为四个阶段：

```
模型选择  →  数据准备  →  微调训练  →  模型验证
```

<a name="model-selection"></a>

### 模型选择

进行监督微调（SFT）时，模型选择归结为两个问题：**选 Base 模型还是 Instruct 模型**，以及**选多大规模**。

对绝大多数应用场景，建议优先选择 **Instruct 模型**。它在 Base 模型之上已经历指令微调与偏好对齐等后训练流程，开箱即具备良好的指令理解与对话能力，因此能降低数据准备和训练的难度，更适合客服问答、内容生成、结构化输出、多轮对话等常见任务。

**Base 模型**则适合高度定制化场景：任务形式非常特殊，或团队拥有大量高质量领域数据，希望从基础状态开始做深度适配。

关于规模：参数量越大的模型通常能力越强，但显存占用、训练成本与推理成本也更高。模型并非"越大越好"，而应结合任务复杂度、硬件资源、响应速度与部署成本综合选择。实践中可以先从成本可控的中小规模 Instruct 模型开始验证，再根据评测效果决定是否扩大规模。

按任务类型的初始选型参考：

| 任务                     | 推荐起点                                |
| ------------------------ | --------------------------------------- |
| 意图识别、文本分类       | Instruct，1B–7B                         |
| 智能客服 FAQ / 工单辅助  | Instruct，1B–14B                        |
| 企业知识库问答 / RAG     | Instruct，7B–14B 起步；复杂场景 14B–32B |
| NL2SQL（自然语言转 SQL） | Instruct，7B–14B 起步；复杂场景 14B–32B |
| 本地轻量部署、边缘设备   | Instruct，0.5B–4B                       |

以上仅作初始选型参考，最终仍应通过任务评测确定。对多数业务微调项目，可先用 7B/8B 或 14B 级别的 Instruct 模型做基线实验；若评测发现复杂推理、长上下文理解或结构化输出稳定性不足，再考虑升级到 32B 或更大参数模型。

<a name="data-preparation"></a>

### 数据准备

微调大语言模型时，**数据是决定模型性能与适用性的关键因素**——模型表现很大程度上取决于训练数据的质量。按来源与可访问性，数据通常分为两类：公共数据源与私有数据源。

**公共数据集**易获取，通常是绝佳的起点：

- [Hugging Face Hub](https://huggingface.co/datasets)——不可或缺的资源，托管数千个数据集，可通过 `datasets` 库轻松访问。支持按任务类型（文本生成、摘要等）、语言与许可证筛选，快速找到符合需求的数据。
- [ModelScope](https://modelscope.cn/datasets)——阿里巴巴旗下模型开放平台，提供大量高质量开源模型与数据集，覆盖自然语言处理、计算机视觉与多模态任务。

**私有数据源**指企业或组织内部拥有的数据集，往往受版权或隐私限制，仅限内部或授权范围内使用：

| 来源               | 示例                                             | 适用场景                                                     |
| ------------------ | ------------------------------------------------ | ------------------------------------------------------------ |
| 企业内部文档       | 产品手册、制度规范、技术文档、历史报告、会议纪要 | 增强模型对企业知识、流程与术语的理解                         |
| 用户反馈与客服数据 | 客户咨询、投诉、评论、售后工单                   | 训练模型理解客户问题、改进客服回复风格与问题分类             |
| 业务系统数据       | 订单记录、交易流水、电子病历、质检记录、设备日志 | 脱敏加工后构造分类、抽取、摘要、风险识别、异常分析等任务样本 |

私有数据通常并非专为微调准备，使用前往往需要清洗、结构化与标注等预处理。为构建高质量的领域训练集，企业可由内部专业团队或外部众包平台对原始数据进行系统化整理与标注。自动化工具也能提升效率，例如开源方案 **EasyDataset**：在人机协同的工作模式下，企业可以更高效地把私有知识转化为高质量微调数据。

拿到数据集后，还需要将其处理成训练所需的专门格式——后面的实现部分会看到，不同的训练方法还需要把数据处理成对应的不同形式。

<a name="training-methods"></a>

### 训练方法

训练阶段是模型真正根据任务数据进行调整的核心环节。把准备好的数据送入模型，让它在已有预训练能力的基础上继续学习，逐渐适应目标数据格式、回答风格、领域知识或偏好要求。

![微调闭环：训练数据 → 模型 → 生成回答与标准答案对比 → 损失 → 参数更新](2-2-2.png)

按**训练目标与数据形式**，LLM 微调可分为多种方法：

| 方法                               | 数据形式                                | 目标                                                       | 成本 / 复杂度            |
| ---------------------------------- | --------------------------------------- | ---------------------------------------------------------- | ------------------------ |
| **SFT**（监督微调）                | 标注对：指令→回答、问题→答案、输入→输出 | 最大化标准答案的出现概率                                   | 低                       |
| **DPO**（直接偏好优化）            | 同一 prompt 下的"更优回答"与"较差回答"  | 相对较差回答更偏好更优回答——学习相对偏好，而非单一标准答案 | 中                       |
| **RLHF**（基于人类反馈的强化学习） | 人工偏好数据 → 奖励模型 → 强化学习优化  | 生成更符合人类偏好的回答                                   | 高（额外的奖励模型阶段） |

按**参数更新方式**，微调又可分为：

- **全参数微调**：更新模型全部参数。训练自由度最高，资源消耗也最大。
- **参数高效微调（PEFT）**：仅更新少量参数或引入少量可训练模块，在显著降低资源消耗的同时高效适配目标任务。常见方法有 **LoRA**、**QLoRA** 等。

<a name="model-validation"></a>

### 模型验证

微调完成后，必须验证模型是否真正学到了目标任务能力。验证不能只看"训练损失下降了"——要结合验证集指标、样例推理结果与实际任务效果，综合判断模型的泛化能力、稳定性与可用性。

通过验证可以发现过拟合、指令跟随能力不足、回答质量不稳定等问题，并为后续的数据优化、超参调整与训练策略改进提供依据。

<a name="hands-on-sft-qwen3-06b-from-scratch"></a>

## 实战：从零开始 SFT Qwen3-0.6B

下面通过一个具体例子讲解 SFT 的基本实现过程。目标：将 **Qwen3-0.6B-Base** 微调成一个遵循人类指令、能进行多轮对话的模型。

<a name="setup-model-and-data"></a>

### 准备：模型与数据

训练数据为 [HuggingFaceH4/ultrachat_200k](https://huggingface.co/datasets/HuggingFaceH4/ultrachat_200k) 数据集，可从魔搭社区下载：

```bash
uv pip install modelscope
modelscope download --dataset HuggingFaceH4/ultrachat_200k \
  --local_dir ./data/ultrachat_200k
```

预训练模型为 `Qwen/Qwen3-0.6B-Base`，同样可在魔搭社区下载：

```bash
modelscope download --model Qwen/Qwen3-0.6B-Base \
  --local_dir ./model/Qwen3-0.6B-Base
```

<a name="step-1-chat-template"></a>

### 第一步：Chat Template

开源大模型厂商或团队在训练指令微调 / 对话模型时，通常都会定义一套固定的 **chat template**，把多轮消息序列转换成模型实际看到的文本格式。

tokenizer 自带这套模板，能把以列表表示的对话转换成符合模型训练格式的单一字符串：

```
[{"role": "system",    "content": "You are a helpful assistant."},
 {"role": "user",      "content": "What is SFT?"},
 {"role": "assistant", "content": "SFT stands for ..."}]

              │  tokenizer.apply_chat_template(...)
              ▼

<|im_start|>system
You are a helpful assistant.<|im_end|>
<|im_start|>user
What is SFT?<|im_end|>
<|im_start|>assistant
SFT stands for ...<|im_end|>
```

![chat-training](2-2-3.png)
在训练时，可以看到如下过程：
![training](2-2-6.png)

在推理过程中，仍然需要使用**相同的 chat template** 来封装输入：将多轮对话历史按照规定的格式组织成 Token 序列，让 LLM 能够根据上下文，继续采用预测下一个 Token（Next Token Prediction）的方式生成回复，从而实现多轮对话：
![inference-training](2-2-5.png)

处理函数：

```python
def get_data_ultrachat_200k(config: SFTConfig, tokenizer) -> List[Dict]:
    import datasets

    ultrachat_200k_data: datasets.DatasetDict = datasets.load_dataset("./data/ultrachat_200k")

    train_data = []
    i = 0

    while True:
        data: List = ultrachat_200k_data["train_sft"][i]["messages"]

        # 前置 system prompt
        data.insert(0, {"role": "system", "content": "You are a helpful assistant."})

        input_ids = tokenizer.apply_chat_template(
            data,
            tokenize=True,
            add_generation_prompt=False,
            truncation=True,
            max_length=2500,
        )

        train_data.append({"input_ids": input_ids})

        i += 1
        if i % 1000 == 0:
            print(f"已经处理了 {i} 条数据")
        # 仅训练 train_data_size 条数据
        if i == config.train_data_size:
            break

    return train_data
```

<a name="step-2-answer-mask"></a>

### 第二步：Answer 掩码

在 SFT 阶段，我们希望模型能够基于用户的问题（或多轮对话历史）进行回答，所以**不应该**对用户输入 prompt 部分的 token 计算损失——只能对 assistant 回答部分的 token 计算损失。**这是 SFT 和预训练之间最本质的区别。**

因此，将数据调用 chat template 处理成以文本表示的对话形式之后，还需要设置 assistant 回答的掩码，后面在计算损失时，仅计算 assistant 回答的损失：

```
<|im_start|>user  What is SFT?<|im_end|>   <|im_start|>assistant  SFT stands for...<|im_end|>
└──────────────── mask = 0（不计算损失） ────────────────┘└────────── mask = 1（计算损失） ──────────┘
```

![answer-mask](2-2-4.png)
掩码的构造方式是定位每一个 assistant 片段——从 `<|im_start|>assistant\n` 之后的 token 开始，直到（并包含）`<|im_end|>`：

```python
def create_answer_mask(input_ids: torch.Tensor, tokenizer) -> torch.Tensor:
    """
    构造 0/1 掩码：仅 assistant 回答部分的 token 为 1。
    input_ids: [batch_size, seq_len]
    returns:   [batch_size, seq_len]
    """
    # assistant 轮次分隔符的 token id
    assistant_header_ids = tokenizer.encode("<|im_start|>assistant\n", add_special_tokens=False)
    im_end_id = tokenizer.encode("<|im_end|>", add_special_tokens=False)[0]
    header_len = len(assistant_header_ids)

    mask = torch.zeros_like(input_ids)
    batch_size, seq_len = input_ids.shape

    for b in range(batch_size):
        ids = input_ids[b].tolist()
        i = 0
        while i <= seq_len - header_len:
            # 找到 assistant 头部 -> 掩码回答主体直到 <|im_end|>
            if ids[i:i + header_len] == assistant_header_ids:
                j = i + header_len
                while j < seq_len and ids[j] != im_end_id:
                    mask[b, j] = 1
                    j += 1
                i = j
            i += 1

    return mask
```

<a name="step-3-loss-function"></a>

### 第三步：损失函数

监督微调的本质是：**在给定特定 prompt 作为输入的前提下，让模型输出的结果尽可能接近训练数据中的答案。**

![loss-essence](2-2-7.png)
形式化地说，目标是最大化模型在给定问题时产生目标回答的概率。由于回答是一个 token 序列，该概率可以分解为各步条件概率的乘积（最大似然思想）：

```
P(Answer | Question) = P(y₁ | Question) · P(y₂ | Question, y₁) · … · P(yₙ | Question, y₁…yₙ₋₁)
```

![loss](2-2-8.png)
SFT 的训练目标就是使该乘积最大化。但这里有一个工程上的坑：每个条件概率都是 0~1 之间的数，多个小于 1 的数连续相乘，结果会指数级缩小：

- 比如每步平均概率 0.05，20 个 token 之后就是 0.05²⁰ ≈ 9.5 × 10⁻²⁷；
- 普通长句几十上百个 token，乘积会迅速跌到计算机浮点数的最小精度以下，变成 0，这叫**数值下溢（underflow）**。

所以结论很明确：数学定义上是乘积，但**工程代码里绝对不会直接算概率乘积**。实际会利用对数的基本性质 `log(a · b) = log a + log b`，把乘法全部变成加法，并添加负号，将最大化问题转换成损失函数常用的最小化问题，再除以（掩码后的）总 token 数量，将总 loss 变成平均 loss，即可得到最终的损失函数：

```
Loss = − (1/N) · Σᵢ log P(yᵢ | Question, y₁…yᵢ₋₁)      （仅对 assistant token 求和）
```

![loss](2-2-9.png)
实现函数：

```python
def compute_loss(output_logits, target_labels, answer_mask):
    """
    计算（掩码、平均后的）负对数似然损失。
    """
    # 1、在词表维度上计算 log-softmax
    log_probs = torch.nn.functional.log_softmax(output_logits, dim=-1)

    # 2、取出每个 target label 对应的对数概率
    target_probs = torch.gather(
        log_probs,
        dim=-1,
        index=target_labels.unsqueeze(-1)
    )

    # 3、取负号得到负对数似然
    negative_target_probs = -target_probs
    negative_target_probs = negative_target_probs.squeeze(-1)

    # 4、添加掩码：仅 assistant token 贡献损失
    losses = torch.mul(negative_target_probs, answer_mask)

    # 5、统计真实（回答）token 数量
    total_tokens_num = answer_mask.sum()

    # 平均损失：没有 assistant answer 的 batch 会事先被过滤掉，
    # 所以此处的 total_tokens_num 一定大于 0
    avg_loss = losses.sum() / total_tokens_num

    return avg_loss
```

<a name="step-4-training-loop"></a>

### 第四步：训练循环

构建好损失函数后，即可开始编写 train 的主逻辑。大模型微调训练的整体流程与传统 NLP 任务类似，包含如下步骤：

1. **张量准备**：遍历数据，对 `input_ids` 进行 padding，获取 input_ids 与 labels；
2. **模型前向传播**：前向传播，获取 lm head 的 logits；
3. **损失计算**：对 logits 和 labels 使用损失函数，计算当前 batch 的损失；
4. **反向传播**：反向传播，计算梯度；
5. **参数更新**：使用特定的优化器（例如 AdamW）对参数进行更新。

```python
def train(model, tokenizer, config: SFTConfig):
    """
    训练脚本
    """
    device = config.device
    model.to(device)
    model.train()
    train_data = get_data_ultrachat_200k(config, tokenizer=tokenizer)

    # 计算有多少个 step
    num_steps = len(train_data) // config.batch_size \
        if len(train_data) % config.batch_size == 0 \
        else len(train_data) // config.batch_size + 1

    # 构造 optimizer
    optimizer = torch.optim.AdamW(model.parameters(), lr=config.max_learning_rate)

    # 构造 writer 对象
    writer = SummaryWriter(config.log_dir)

    import tqdm
    progress_bar = tqdm.tqdm(total=num_steps)
    train_step_losses = []
    pad_token_id = tokenizer.pad_token_id

    for step in range(num_steps):
        # 1、获取当前批次数据，并进行 padding 处理
        batch_data = train_data[step * config.batch_size:(step + 1) * config.batch_size]
        max_len = max([len(seqs["input_ids"]) for seqs in batch_data])
        padded_data = []
        for ids in batch_data:
            padding_length = max_len - len(ids["input_ids"])
            padded_sequence = torch.nn.functional.pad(
                torch.tensor(ids["input_ids"], dtype=torch.long),
                (0, padding_length),
                value=pad_token_id,
            ).tolist()
            padded_data.append(padded_sequence)

        # 2、将数据转换为 tensor
        padded_data = torch.tensor(padded_data, dtype=torch.long).to(device)

        # 3、获取前向传播的 input_ids 与 target_labels（左移一位）
        input_ids = padded_data[:, :-1]
        target_labels = padded_data[:, 1:]

        # 4、算掩码：排除 padding token 与非回答 token
        padding_mask = torch.where(input_ids == pad_token_id, 0, 1)
        answer_mask = create_answer_mask(input_ids, tokenizer)
        final_loss_mask = padding_mask & answer_mask

        # 5、前向传播
        output_logits = model(input_ids).logits

        # 6、计算损失
        loss = compute_loss(output_logits, target_labels, final_loss_mask)

        # 7、反向传播
        loss.backward()
        progress_bar.update(1)
        progress_bar.set_postfix({"loss": loss.item()})
        train_step_losses.append(loss.item())

        # 8、学习率更新（余弦退火 + warmup）
        current_learning_rate = cosine_decay(
            current_step=step,
            warmup_ratio=config.warmup_ratio,
            min_learning_rate=config.min_learing_rate,
            max_learning_rate=config.max_learning_rate,
            total_steps=num_steps,
        )
        writer.add_scalar("learning_rate", current_learning_rate, step)
        for param_group in optimizer.param_groups:
            param_group["lr"] = current_learning_rate

        optimizer.step()
        optimizer.zero_grad()

        # 将日志写入 writer
        should_log = step % config.log_iter == 0 or step == num_steps - 1
        if should_log:
            # log 最近 log_iter 步的平均损失
            average_loss = train_step_losses[-config.log_iter:]
            writer.add_scalar("train_loss", np.mean(average_loss), step)
```

<a name="step-5-inference-verification"></a>

### 第五步：推理验证

使用 `model.generate()` 可以对训练好的模型进行推理测试：

```python
from transformers import AutoModelForCausalLM, AutoTokenizer
from argparse import ArgumentParser

parser = ArgumentParser()
parser.add_argument("--prompt", type=str)
parser.add_argument("--model_path", type=str)
args = parser.parse_args()

# 1、加载模型和 tokenizer
model = AutoModelForCausalLM.from_pretrained(args.model_path)
tokenizer = AutoTokenizer.from_pretrained(args.model_path)

model.eval()
model.to("cuda")

# 2、对 prompt 进行 tokenize
prompt = args.prompt
# 为什么要传入 add_generation_prompt=True？因为我们的掩码当中，对
# "<|im_start|>assistant\n" 这三个 token 没有计算损失。没有计算损失，就意味着
# 模型没有学习到这三个 token 的分布，它学习的是如何沿着这三个 token 回答。
# 所以推理时必须自己补上它们，作为开始生成的提示。
message_list = [
    {"role": "system", "content": "你是一个专业的助手"},
    {"role": "user", "content": prompt},
]
inputs = tokenizer.apply_chat_template(
    message_list,
    tokenize=True,
    add_generation_prompt=True,
    return_tensors="pt",
)

# 3、调用 generate 方法，进行自回归生成
input_ids = inputs["input_ids"].to("cuda")
attention_mask = inputs["attention_mask"].to("cuda")
output_ids = model.generate(
    input_ids=input_ids,
    attention_mask=attention_mask,
    eos_token_id=[151643, 151645],
    max_new_tokens=128,
)
res_token_ids = output_ids[0][len(input_ids[0]):]
print(tokenizer.decode(res_token_ids))
```

<a name="pitfalls-overfitting-and-catastrophic-forgetting"></a>

## 陷阱：过拟合与灾难性遗忘

使用 SFT 微调时，如果训练轮次过多、学习率过高，或训练数据规模较小且分布单一，模型可能会过度拟合微调数据：对训练数据相关任务表现较好，但在通用知识、通用指令遵循或训练集外问题上的表现下降。这种现象在一定程度上表现为**灾难性遗忘**——模型原有的通用能力被新任务数据覆盖或削弱。

解决方案：

| 策略                     | 具体做法                                                                                                                                                   |
| ------------------------ | ---------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **控制训练轮次与学习率** | 结合验证集效果进行早停等。对小规模数据，一般可先尝试训练 1–2 个 epoch，再根据验证集和实际效果调整                                                          |
| **构造混合数据**         | 训练数据中除实际任务所需数据外，还可混入一些通用能力数据，例如适当加入高质量的通用指令数据、通用回答数据，使用混合数据训练，以降低模型对单一任务的过度偏移 |
| **设定两类测评集**       | 设定任务能力与通用能力两类测评集，在微调后同时评估，避免只优化特定任务而牺牲基础能力                                                                       |

<a name="faq"></a>

## 常见问题

**Q1：应该微调 Base 模型还是 Instruct 模型？**

绝大多数应用从 Instruct 模型开始。它已具备良好的指令理解与对话能力，对数据量和训练投入的要求更低。Base 模型仅用于高度定制化场景——任务形式非常特殊，或拥有大量高质量领域数据、目标是深度适配。

**Q2：只有几百条标注数据，值得微调吗？**

先尝试 Prompt Engineering 和 RAG——成本更低，且往往足够。若确实要以极少数据（少于 300 条）微调，请使用 Instruct 模型，将 epoch 控制在 1–2，并混入通用指令数据以避免灾难性遗忘。

**Q3：SFT 与预训练的本质区别是什么？**

损失掩码。预训练对所有 token 计算损失；SFT **只对 assistant 回答部分的 token** 计算损失。模型学到的是"基于 prompt 回答"，而不是"复述 prompt"。

**Q4：为什么损失函数里不直接把 token 概率相乘？**

数值下溢。每个 token 的概率都小于 1，几十个相乘会跌破浮点数精度变成 0。取对数把乘积变成求和，再加负号把最大化变成最小化。

**Q5：推理时为什么需要 `add_generation_prompt=True`？**

因为 answer 掩码把 `<|im_start|>assistant\n` 这几个头部 token 排除在损失之外——模型从未学习**生成**它们，只学习在其后**接续回答**。所以推理时必须补上这个头部，作为开始回答的提示。

**Q6：SFT、DPO、RLHF 怎么选？**

有标注的"指令→回答"对、希望模型模仿标准答案，用 SFT。有偏好对（同一 prompt 下更好与更差的回答）、希望以中等成本学习相对偏好，用 DPO。需要最强的行为对齐、且能承担额外的奖励模型训练阶段与流程复杂度，用 RLHF。

**Q7：模型规模怎么选？**

不是"越大越好"。结合任务复杂度、硬件资源、响应速度与部署成本综合选择。多数业务项目以 7B/8B 或 14B 的 Instruct 模型为稳妥基线；仅当评测发现复杂推理、长上下文或结构化输出稳定性不足时，再升级到 32B 及以上。

<a name="summary"></a>

## 总结

- **微调将通用 LLM 适配到特定任务、风格、领域或偏好**——但先尝试 Prompt Engineering 与 RAG，并优先以 Instruct 模型为起点。
- **整体流程四个阶段**：模型选择 → 数据准备 → 训练 → 验证。模型选型是能力与成本的权衡；数据质量决定模型性能的上限。
- **训练方法按目标区分**（SFT 模仿标准答案、DPO 学习相对偏好、RLHF 借助奖励模型对齐），**也按参数更新方式区分**（全参数微调 vs. LoRA/QLoRA 等参数高效微调）。
- **SFT 实现可归结为几个核心思想**：chat template 将对话转换为 token 序列；answer 掩码把损失限制在 assistant token 上——这是与预训练的本质区别；损失为平均负对数似然（对数求和、绝不直接概率连乘，以避免下溢）；训练循环为标准的 padding → 前向 → 损失 → 反向 → 优化器更新；推理时需补回生成提示。
- **警惕过拟合与灾难性遗忘**：控制训练轮次与学习率、混入通用数据、并行评估任务能力与通用能力。
