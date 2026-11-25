//! The second converter: naga writes SPIR-V, Khronos' SPIRV-Cross turns it into MSL. SPIRV-Cross makes one MSL file per
//! entry point, so the vertex, fragment and state functions each come as their own source.

use naga::back::spv;
use naga::valid::ModuleInfo;
use naga::{Module, ShaderStage};
use spirv_cross2::compile::msl::{BindTarget, MslVersion, ResourceBinding};
use spirv_cross2::compile::CompilableTarget;
use spirv_cross2::spirv::ExecutionModel;
use spirv_cross2::targets::Msl;
use spirv_cross2::{Compiler, Module as SpvModule};

/// MSL for one entry point of `module`.
pub fn entry_to_msl(module: &Module, info: &ModuleInfo, entry: &str, stage: ShaderStage) -> Result<String, String> {
    let mut options = spv::Options::default();
    options.flags.remove(spv::WriterFlags::ADJUST_COORDINATE_SPACE);   // Metal's clip space is what naga's MSL writer assumes too
    options.flags.remove(spv::WriterFlags::DEBUG);
    let pipeline = spv::PipelineOptions { shader_stage: stage, entry_point: entry.to_string() };
    let words = spv::write_vec(module, info, &options, Some(&pipeline)).map_err(|e| format!("SPIR-V backend: {e}"))?;

    let mut compiler = Compiler::<Msl>::new(SpvModule::from_words(&words)).map_err(|e| format!("SPIRV-Cross: {e}"))?;
    let model = match stage {
        ShaderStage::Vertex => ExecutionModel::Vertex,
        _ => ExecutionModel::Fragment,
    };
    // The same slots as the naga path: buffer 0 (frame), sampler 0, textures 0...12 for bindings 2...14.
    let mut add = |binding: u32, target: BindTarget| {
        compiler
            .add_resource_binding(model, ResourceBinding::Qualified { set: 0, binding }, &target)
            .map_err(|e| format!("SPIRV-Cross: {e}"))
    };
    add(0, BindTarget { buffer: 0, texture: 0, sampler: 0, count: None })?;
    add(1, BindTarget { buffer: 0, texture: 0, sampler: 0, count: None })?;
    for b in 2..=14u32 {
        add(b, BindTarget { buffer: 0, texture: b - 2, sampler: 0, count: None })?;
    }
    let mut msl = <Msl as CompilableTarget>::options();
    msl.version = MslVersion::new(3, 0, 0);
    let out = compiler.compile(&msl).map_err(|e| format!("SPIRV-Cross: {e}"))?;
    Ok(out.to_string())
}
